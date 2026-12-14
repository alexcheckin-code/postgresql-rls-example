CREATE SCHEMA pm;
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
