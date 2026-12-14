BEGIN;
DO $audit$ DECLARE
r text := $r$CREATE ROLE pm_app NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE pm_demo_11111111111141118111111111111111 NOLOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE pm_demo_22222222222242228222222222222222 NOLOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE pm_demo_33333333333343338333333333333333 NOLOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE pm_demo_44444444444444448444444444444444 NOLOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT pm_app TO pm_demo_11111111111141118111111111111111,pm_demo_22222222222242228222222222222222,pm_demo_33333333333343338333333333333333,pm_demo_44444444444444448444444444444444;
GRANT pm_demo_11111111111141118111111111111111,pm_demo_22222222222242228222222222222222,pm_demo_33333333333343338333333333333333,pm_demo_44444444444444448444444444444444,pm_app TO CURRENT_USER;
$r$;
i text := $i$CREATE SCHEMA pm_private;
REVOKE ALL ON SCHEMA pm_private FROM PUBLIC;
CREATE FUNCTION pm_private.actor_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$ SELECT substring(current_user::text from '^pm_demo_([0-9a-f]{32})$')::uuid $$;
REVOKE ALL ON FUNCTION pm_private.actor_id() FROM PUBLIC;
GRANT USAGE ON SCHEMA pm_private TO pm_app;
GRANT EXECUTE ON FUNCTION pm_private.actor_id() TO pm_app;
$i$;
co text := $co$CREATE SCHEMA pm;
REVOKE ALL ON SCHEMA pm FROM PUBLIC;
GRANT USAGE ON SCHEMA pm TO pm_app;
CREATE TABLE pm.projects (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 owner_id uuid NOT NULL DEFAULT pm_private.actor_id(),
 name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 200),
 UNIQUE (id,owner_id)
);
CREATE TABLE pm.members (
 project_id uuid NOT NULL,
 owner_id uuid NOT NULL DEFAULT pm_private.actor_id(),
 user_id uuid NOT NULL,
 role text NOT NULL CHECK (role IN ('editor','viewer')),
 PRIMARY KEY (project_id,owner_id,user_id),
 FOREIGN KEY (project_id,owner_id) REFERENCES pm.projects(id,owner_id) ON DELETE CASCADE,
 CHECK (user_id <> owner_id)
);
CREATE TABLE pm.tasks (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 project_id uuid NOT NULL REFERENCES pm.projects(id) ON DELETE CASCADE,
 title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 500),
 done boolean NOT NULL DEFAULT false
);
CREATE INDEX members_actor_idx ON pm.members(user_id,project_id);
CREATE INDEX tasks_project_idx ON pm.tasks(project_id);
ALTER TABLE pm.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm.projects FORCE ROW LEVEL SECURITY;
ALTER TABLE pm.members ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm.members FORCE ROW LEVEL SECURITY;
ALTER TABLE pm.tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm.tasks FORCE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA pm FROM PUBLIC, pm_app;
GRANT SELECT, DELETE ON pm.projects, pm.members, pm.tasks TO pm_app;
GRANT INSERT (name), UPDATE (name) ON pm.projects TO pm_app;
GRANT INSERT (project_id,user_id,role), UPDATE (role) ON pm.members TO pm_app;
GRANT INSERT (project_id,title,done), UPDATE (title,done) ON pm.tasks TO pm_app;
CREATE POLICY projects_read ON pm.projects FOR SELECT TO pm_app USING (
 owner_id=(SELECT pm_private.actor_id()) OR EXISTS (SELECT 1 FROM pm.members m WHERE m.project_id=projects.id AND m.user_id=(SELECT pm_private.actor_id()))
);
CREATE POLICY projects_create ON pm.projects FOR INSERT TO pm_app WITH CHECK (owner_id=(SELECT pm_private.actor_id()));
CREATE POLICY projects_change ON pm.projects FOR UPDATE TO pm_app USING (owner_id=(SELECT pm_private.actor_id())) WITH CHECK (owner_id=(SELECT pm_private.actor_id()));
CREATE POLICY projects_remove ON pm.projects FOR DELETE TO pm_app USING (owner_id=(SELECT pm_private.actor_id()));
CREATE POLICY members_read ON pm.members FOR SELECT TO pm_app USING (owner_id=(SELECT pm_private.actor_id()) OR user_id=(SELECT pm_private.actor_id()));
CREATE POLICY members_create ON pm.members FOR INSERT TO pm_app WITH CHECK (owner_id=(SELECT pm_private.actor_id()));
CREATE POLICY members_change ON pm.members FOR UPDATE TO pm_app USING (owner_id=(SELECT pm_private.actor_id())) WITH CHECK (owner_id=(SELECT pm_private.actor_id()));
CREATE POLICY members_remove ON pm.members FOR DELETE TO pm_app USING (owner_id=(SELECT pm_private.actor_id()));
CREATE POLICY tasks_read ON pm.tasks FOR SELECT TO pm_app USING (EXISTS (SELECT 1 FROM pm.projects p WHERE p.id=tasks.project_id));
CREATE FUNCTION pm_private.can_edit(pid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
 SELECT EXISTS (SELECT 1 FROM pm.projects p WHERE p.id=pid AND p.owner_id=(SELECT pm_private.actor_id()))
 OR EXISTS (SELECT 1 FROM pm.members m WHERE m.project_id=pid AND m.user_id=(SELECT pm_private.actor_id()) AND m.role='editor')
$$;
REVOKE ALL ON FUNCTION pm_private.can_edit(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION pm_private.can_edit(uuid) TO pm_app;
CREATE POLICY tasks_create ON pm.tasks FOR INSERT TO pm_app WITH CHECK (pm_private.can_edit(project_id));
CREATE POLICY tasks_change ON pm.tasks FOR UPDATE TO pm_app USING (pm_private.can_edit(project_id)) WITH CHECK (pm_private.can_edit(project_id));
CREATE POLICY tasks_remove ON pm.tasks FOR DELETE TO pm_app USING (pm_private.can_edit(project_id));
$co$;
tst text := $tst$DO $test$
DECLARE p uuid; q uuid; t uuid; u uuid;
BEGIN
 SET LOCAL ROLE pm_demo_11111111111141118111111111111111;
 IF pm_private.actor_id() IS DISTINCT FROM '11111111-1111-4111-8111-111111111111'::uuid THEN RAISE EXCEPTION 'owner identity'; END IF;
 INSERT INTO pm.projects(name) VALUES ('Shared project') RETURNING id INTO p;
 INSERT INTO pm.tasks(project_id,title) VALUES(p,'Owner task') RETURNING id INTO t;
 INSERT INTO pm.members(project_id,user_id,role) VALUES(p,'22222222-2222-4222-8222-222222222222','editor'),(p,'33333333-3333-4333-8333-333333333333','viewer');
 IF (SELECT count(*) FROM pm.members) <> 2 THEN RAISE EXCEPTION 'owner membership'; END IF;
 UPDATE pm.projects SET name='Renamed' WHERE id=p;
 IF NOT FOUND THEN RAISE EXCEPTION 'owner rename'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_44444444444444448444444444444444;
 INSERT INTO pm.projects(name) VALUES('Private project') RETURNING id INTO q;
 INSERT INTO pm.tasks(project_id,title) VALUES(q,'Private task');
 IF (SELECT count(*) FROM pm.projects) <> 1 OR EXISTS(SELECT 1 FROM pm.tasks WHERE id=t) THEN RAISE EXCEPTION 'outsider read'; END IF;
 UPDATE pm.tasks SET title='attack' WHERE id=t;
 IF FOUND THEN RAISE EXCEPTION 'outsider update'; END IF;
 DELETE FROM pm.tasks WHERE id=t;
 IF FOUND THEN RAISE EXCEPTION 'outsider delete'; END IF;
 BEGIN INSERT INTO pm.tasks(project_id,title) VALUES(p,'attack'); RAISE EXCEPTION 'outsider insert'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,'44444444-4444-4444-8444-444444444444','editor'); RAISE EXCEPTION 'self join'; EXCEPTION WHEN check_violation OR foreign_key_violation OR insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,'33333333-3333-4333-8333-333333333333','editor'); RAISE EXCEPTION 'outsider invites'; EXCEPTION WHEN foreign_key_violation OR insufficient_privilege THEN NULL; END;
 IF pg_has_role(current_user,'pm_demo_11111111111141118111111111111111','SET') THEN RAISE EXCEPTION 'role membership escalation'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_33333333333343338333333333333333;
 IF (SELECT count(*) FROM pm.projects) <> 1 OR (SELECT count(*) FROM pm.tasks) <> 1 OR (SELECT count(*) FROM pm.members) <> 1 THEN RAISE EXCEPTION 'viewer scope'; END IF;
 UPDATE pm.tasks SET done=true WHERE id=t;
 IF FOUND THEN RAISE EXCEPTION 'viewer update'; END IF;
 DELETE FROM pm.tasks WHERE id=t;
 IF FOUND THEN RAISE EXCEPTION 'viewer delete'; END IF;
 BEGIN INSERT INTO pm.tasks(project_id,title) VALUES(p,'attack'); RAISE EXCEPTION 'viewer insert'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE pm.members SET role='editor' WHERE project_id=p AND user_id=pm_private.actor_id();
 IF FOUND THEN RAISE EXCEPTION 'viewer escalation'; END IF;
 BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,'44444444-4444-4444-8444-444444444444','editor'); RAISE EXCEPTION 'viewer invites'; EXCEPTION WHEN foreign_key_violation OR insufficient_privilege THEN NULL; END;
 UPDATE pm.projects SET name='attack' WHERE id=p;
 IF FOUND THEN RAISE EXCEPTION 'viewer rename'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_22222222222242228222222222222222;
 IF (SELECT count(*) FROM pm.projects) <> 1 OR (SELECT count(*) FROM pm.tasks) <> 1 THEN RAISE EXCEPTION 'editor scope'; END IF;
 UPDATE pm.tasks SET done=true WHERE id=t;
 IF NOT FOUND THEN RAISE EXCEPTION 'editor update'; END IF;
 INSERT INTO pm.tasks(project_id,title) VALUES(p,'Editor task') RETURNING id INTO u;
 DELETE FROM pm.tasks WHERE id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'editor delete'; END IF;
 BEGIN UPDATE pm.tasks SET project_id=q WHERE id=t; RAISE EXCEPTION 'move across tenants'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE pm.projects SET owner_id=pm_private.actor_id() WHERE id=p; RAISE EXCEPTION 'take ownership'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE pm.members SET role='viewer' WHERE project_id=p;
 IF FOUND THEN RAISE EXCEPTION 'editor membership change'; END IF;
 DELETE FROM pm.projects WHERE id=p;
 IF FOUND THEN RAISE EXCEPTION 'editor project delete'; END IF;
 BEGIN TRUNCATE pm.tasks; RAISE EXCEPTION 'truncate'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_11111111111141118111111111111111;
 IF (SELECT done FROM pm.tasks WHERE id=t) IS DISTINCT FROM true THEN RAISE EXCEPTION 'editor change not persisted'; END IF;
 UPDATE pm.members SET role='viewer' WHERE project_id=p AND user_id='22222222-2222-4222-8222-222222222222';
 IF NOT FOUND THEN RAISE EXCEPTION 'owner downgrade'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_22222222222242228222222222222222;
 UPDATE pm.tasks SET done=false WHERE id=t;
 IF FOUND THEN RAISE EXCEPTION 'downgraded editor write'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_11111111111141118111111111111111;
 DELETE FROM pm.members WHERE project_id=p AND user_id='33333333-3333-4333-8333-333333333333';
 IF NOT FOUND THEN RAISE EXCEPTION 'owner revoke'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_33333333333343338333333333333333;
 IF EXISTS(SELECT 1 FROM pm.projects) OR EXISTS(SELECT 1 FROM pm.tasks) THEN RAISE EXCEPTION 'revoked viewer read'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_app;
 IF pm_private.actor_id() IS NOT NULL OR EXISTS(SELECT 1 FROM pm.projects) OR EXISTS(SELECT 1 FROM pm.tasks) THEN RAISE EXCEPTION 'anonymous access'; END IF;
 BEGIN INSERT INTO pm.projects(name) VALUES('anonymous'); RAISE EXCEPTION 'anonymous create'; EXCEPTION WHEN insufficient_privilege OR not_null_violation THEN NULL; END;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_11111111111141118111111111111111;
 DELETE FROM pm.tasks WHERE id=t;
 IF NOT FOUND THEN RAISE EXCEPTION 'owner task delete'; END IF;
 INSERT INTO pm.tasks(project_id,title) VALUES(p,'Cascade test');
 DELETE FROM pm.projects WHERE id=p;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM pm.tasks WHERE project_id=p) OR EXISTS(SELECT 1 FROM pm.members WHERE project_id=p) THEN RAISE EXCEPTION 'owner project delete cascade'; END IF;
 RESET ROLE;
 SET LOCAL ROLE pm_demo_44444444444444448444444444444444;
 IF (SELECT count(*) FROM pm.tasks WHERE project_id=q) <> 1 THEN RAISE EXCEPTION 'unrelated project damaged'; END IF;
 RESET ROLE;
END;
$test$;
$tst$;
p uuid; q uuid; t uuid; a uuid:='11111111-1111-4111-8111-111111111111'; b uuid:='22222222-2222-4222-8222-222222222222'; c uuid:='33333333-3333-4333-8333-333333333333'; d uuid:='44444444-4444-4444-8444-444444444444'; b2 uuid:='55555555-5555-4555-8555-555555555555'; err1 text; err2 text; err3 text; err4 text; mut1 text; mut2 text; mutread boolean; plan json; n int; BEGIN
IF to_regnamespace('pm') IS NOT NULL OR to_regnamespace('pm_private') IS NOT NULL OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname LIKE 'pm_demo_%' OR rolname='pm_app') THEN RAISE EXCEPTION 'unsafe preflight or rollback failure'; END IF;
IF ARRAY[encode(sha256(convert_to(r,'UTF8')),'hex'),encode(sha256(convert_to(i,'UTF8')),'hex'),encode(sha256(convert_to(co,'UTF8')),'hex'),encode(sha256(convert_to(tst,'UTF8')),'hex')] IS DISTINCT FROM ARRAY['2fd9aef9258b78213cea3766102fe06e050314ea536978d4fea3a20c88dde7b8','0fc4c591bf587f1ca8a0affaf113b429f4761d538d3e117d70160e9d5b727d5e','2bd46f7e7860aec6fb12c2de5ab2bf28e52c8e700602110e3a0e8a405f10e6fb','d42d64380ab3124695d9e16ffc6a96b3613b953672102f59a6b0c965e480521d'] THEN RAISE EXCEPTION 'hash mismatch'; END IF;
BEGIN EXECUTE r; EXECUTE i; EXECUTE co;
SET LOCAL ROLE pm_demo_11111111111141118111111111111111;
INSERT INTO pm.projects(name) VALUES('Audit A') RETURNING id INTO p;
INSERT INTO pm.tasks(project_id,title) VALUES(p,'Hidden') RETURNING id INTO t;
INSERT INTO pm.members(project_id,user_id,role) VALUES(p,b,'editor'),(p,c,'viewer');
RESET ROLE;
SET LOCAL ROLE pm_demo_44444444444444448444444444444444;
INSERT INTO pm.projects(name) VALUES('Audit D') RETURNING id INTO q;
INSERT INTO pm.tasks(project_id,title) VALUES(q,'Visible');
IF EXISTS(SELECT 1 FROM pm.projects WHERE id=p) OR EXISTS(SELECT 1 FROM pm.tasks WHERE id=t) OR EXISTS(SELECT 1 FROM pm.members WHERE project_id=p) THEN RAISE EXCEPTION 'cross read'; END IF;
UPDATE pm.projects SET name='attack' WHERE id=p; IF FOUND THEN RAISE EXCEPTION 'cross update'; END IF;
DELETE FROM pm.projects WHERE id=p; IF FOUND THEN RAISE EXCEPTION 'cross delete'; END IF;
DELETE FROM pm.members WHERE project_id=p; IF FOUND THEN RAISE EXCEPTION 'cross membership delete'; END IF;
BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,c,'editor'); EXCEPTION WHEN OTHERS THEN err1:=SQLSTATE; END;
BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,b2,'editor'); EXCEPTION WHEN OTHERS THEN err2:=SQLSTATE; END;
BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(gen_random_uuid(),c,'editor'); EXCEPTION WHEN OTHERS THEN err3:=SQLSTATE; END;
IF err1 IS DISTINCT FROM '23503' OR err2 IS DISTINCT FROM err1 OR err3 IS DISTINCT FROM err1 THEN RAISE EXCEPTION 'constraint discrepancy: % % %',err1,err2,err3; END IF;
BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,c,'editor') ON CONFLICT DO NOTHING; EXCEPTION WHEN OTHERS THEN err4:=SQLSTATE; END;
IF err4 IS DISTINCT FROM '23503' THEN RAISE EXCEPTION 'on conflict bypass: %',err4; END IF;
BEGIN INSERT INTO pm.members(project_id,owner_id,user_id,role) VALUES(p,a,c,'editor'); RAISE EXCEPTION 'owner spoof'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
BEGIN UPDATE pm.tasks SET project_id=p WHERE project_id=q; RAISE EXCEPTION 'task move'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
PERFORM set_config('request.jwt.claim.sub',a::text,true);
PERFORM set_config('request.jwt.claims',json_build_object('sub',a)::text,true);
IF pm_private.actor_id() IS DISTINCT FROM d THEN RAISE EXCEPTION 'identity spoof'; END IF;
IF pm_private.can_edit(p) OR NOT pm_private.can_edit(q) THEN RAISE EXCEPTION 'helper access'; END IF;
EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) SELECT * FROM pm.tasks' INTO plan;
RESET ROLE;
SET LOCAL ROLE pm_demo_33333333333343338333333333333333;
DELETE FROM pm.members WHERE project_id=p; IF FOUND THEN RAISE EXCEPTION 'viewer delete member'; END IF;
DELETE FROM pm.projects WHERE id=p; IF FOUND THEN RAISE EXCEPTION 'viewer delete project'; END IF;
BEGIN INSERT INTO pm.tasks(project_id,title) VALUES(p,'x') ON CONFLICT DO NOTHING; RAISE EXCEPTION 'viewer upsert'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
RESET ROLE;
SET LOCAL ROLE pm_demo_22222222222242228222222222222222;
DELETE FROM pm.members WHERE project_id=p; IF FOUND THEN RAISE EXCEPTION 'editor delete member'; END IF;
UPDATE pm.projects SET name='attack' WHERE id=p; IF FOUND THEN RAISE EXCEPTION 'editor rename'; END IF;
RESET ROLE;
SET LOCAL ROLE pm_app;
IF EXISTS(SELECT 1 FROM pm.projects) OR EXISTS(SELECT 1 FROM pm.members) OR EXISTS(SELECT 1 FROM pm.tasks) THEN RAISE EXCEPTION 'missing identity read'; END IF;
UPDATE pm.tasks SET done=true; IF FOUND THEN RAISE EXCEPTION 'missing identity update'; END IF;
DELETE FROM pm.projects; IF FOUND THEN RAISE EXCEPTION 'missing identity delete'; END IF;
RESET ROLE;
-- mutation: restore historical unsafe uniqueness on synthetic tables only
BEGIN
ALTER TABLE pm.members ADD UNIQUE(project_id,user_id);
SET LOCAL ROLE pm_demo_44444444444444448444444444444444;
BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,c,'editor'); EXCEPTION WHEN OTHERS THEN mut1:=SQLSTATE; END;
BEGIN INSERT INTO pm.members(project_id,user_id,role) VALUES(p,b2,'editor'); EXCEPTION WHEN OTHERS THEN mut2:=SQLSTATE; END;
RESET ROLE; RAISE EXCEPTION USING ERRCODE='ZX002',MESSAGE='mutation rollback';
EXCEPTION WHEN SQLSTATE 'ZX002' THEN NULL; END;
-- mutation: permissive read on tasks only
BEGIN
ALTER POLICY tasks_read ON pm.tasks USING (true);
SET LOCAL ROLE pm_demo_44444444444444448444444444444444;
SELECT EXISTS(SELECT 1 FROM pm.tasks WHERE id=t) INTO mutread;
RESET ROLE; RAISE EXCEPTION USING ERRCODE='ZX002',MESSAGE='mutation rollback';
EXCEPTION WHEN SQLSTATE 'ZX002' THEN NULL; END;
IF mut1 IS DISTINCT FROM '23505' OR mut2 IS DISTINCT FROM '23503' OR NOT mutread THEN RAISE EXCEPTION 'mutation not caught'; END IF;

RAISE EXCEPTION USING ERRCODE='ZX001',MESSAGE='audit rollback'; EXCEPTION WHEN SQLSTATE 'ZX001' THEN NULL; END;
IF to_regnamespace('pm') IS NOT NULL OR to_regnamespace('pm_private') IS NOT NULL OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname LIKE 'pm_demo_%' OR rolname='pm_app') THEN RAISE EXCEPTION 'unsafe preflight or rollback failure'; END IF;
PERFORM set_config('oio.audit_result',json_build_object('negative_checks','PASS','constraint_states',ARRAY[err1,err2,err3,err4],'mutation_states',ARRAY[mut1,mut2],'permissive_mutation_detected',mutread,'outsider_explain',plan,'rolled_back',true)::text,true);
END $audit$;
SELECT current_setting('oio.audit_result',true) AS audit;
ROLLBACK;
