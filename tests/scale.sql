\set ON_ERROR_STOP on
\timing on
BEGIN;
-- Disposable test cluster; all generated data is synthetic.
SET ROLE pm_demo_11111111111141118111111111111111;
INSERT INTO pm.projects(name) SELECT 'owner-project-' || n FROM generate_series(1,1000) n;
RESET ROLE;
SET ROLE pm_demo_44444444444444448444444444444444;
INSERT INTO pm.projects(name) SELECT 'other-project-' || n FROM generate_series(1,1000) n;
RESET ROLE;
-- Administrator fixture loading; policies are tested using restricted roles below.
INSERT INTO pm.tasks(project_id,title)
SELECT p.id, 'synthetic-task-' || n FROM pm.projects p
CROSS JOIN generate_series(1,50) n WHERE p.name LIKE '%-project-%';
ANALYZE pm.projects;
ANALYZE pm.tasks;
SET ROLE pm_demo_11111111111141118111111111111111;
DO $$
DECLARE actual bigint;
BEGIN
  SELECT count(*) INTO actual FROM pm.tasks;
  IF actual <> 50000 + 1 THEN RAISE EXCEPTION 'Unexpected owner count %', actual; END IF;
END $$;
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
SELECT count(*) FROM pm.tasks;
RESET ROLE;
SET ROLE pm_demo_33333333333343338333333333333333;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pm.tasks) THEN RAISE EXCEPTION 'Revoked viewer saw rows'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
SELECT 'SCALE_CHECK_PASS: 2000 synthetic projects, 100000 synthetic tasks, one existing test task' AS result;
