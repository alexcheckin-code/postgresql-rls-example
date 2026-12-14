CREATE SCHEMA pm_private;
REVOKE ALL ON SCHEMA pm_private FROM PUBLIC;
CREATE FUNCTION pm_private.actor_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$ SELECT substring(current_user::text from '^pm_demo_([0-9a-f]{32})$')::uuid $$;
REVOKE ALL ON FUNCTION pm_private.actor_id() FROM PUBLIC;
GRANT USAGE ON SCHEMA pm_private TO pm_app;
GRANT EXECUTE ON FUNCTION pm_private.actor_id() TO pm_app;
