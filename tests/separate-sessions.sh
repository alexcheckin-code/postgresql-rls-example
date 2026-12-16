#!/usr/bin/env bash
set -euo pipefail
# Run only against the CI-created disposable container. Never use production.
container=${1:?disposable container name required}
owner=pm_demo_11111111111141118111111111111111
editor=pm_demo_22222222222242228222222222222222
viewer=pm_demo_33333333333343338333333333333333
outsider=pm_demo_44444444444444448444444444444444
admin() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres "$@"; }
declare -A passwords
actor() {
    local role=$1
    shift
    docker exec -i -e PGPASSWORD="${passwords[$role]}" "$container" psql -X -qAt -v ON_ERROR_STOP=1 -h 127.0.0.1 -U "$role" -d postgres "$@"
}
# The container is destroyed by the workflow; roles and fixtures are synthetic.
admin -f /audit/tests/roles.sql -f /audit/migrations/001_native_identity.sql -f /audit/migrations/002_projects.sql
for role in "$owner" "$editor" "$viewer" "$outsider"; do
    passwords[$role]=$(openssl rand -hex 24)
    admin -c "ALTER ROLE $role LOGIN PASSWORD '${passwords[$role]}'" >/dev/null
done
admin <<SQL
SET ROLE $owner;
INSERT INTO pm.projects(name) VALUES ('Session isolation fixture');
RESET ROLE;
SQL
# Use the real owner-created project ID; no ability to set IDs is granted to actors.
project=$(actor "$owner" -c 'SELECT id FROM pm.projects')
[[ -n "$project" ]]
actor "$owner" -c "INSERT INTO pm.members(project_id,user_id,role) VALUES ('$project','22222222-2222-4222-8222-222222222222','editor'),('$project','33333333-3333-4333-8333-333333333333','viewer')" >/dev/null
actor "$editor" -c "INSERT INTO pm.tasks(project_id,title) VALUES ('$project','Editor task')" >/dev/null
[[ $(actor "$owner" -c 'SELECT count(*) FROM pm.tasks') == 1 ]]
[[ $(actor "$viewer" -c 'SELECT count(*) FROM pm.tasks') == 1 ]]
[[ $(actor "$outsider" -c 'SELECT count(*) FROM pm.tasks') == 0 ]]
[[ $(actor "$viewer" -c 'WITH u AS (UPDATE pm.tasks SET done=true RETURNING 1) SELECT count(*) FROM u') == 0 ]]
if actor "$outsider" -c "SET ROLE $owner" >/dev/null 2>&1; then
    echo 'Unexpected role escalation' >&2
    exit 1
fi
actor "$owner" -c "DELETE FROM pm.members WHERE project_id='$project' AND user_id='33333333-3333-4333-8333-333333333333'" >/dev/null
[[ $(actor "$viewer" -c 'SELECT count(*) FROM pm.tasks') == 0 ]]
if docker exec -i -e PGPASSWORD="${passwords[$outsider]}" "$container" psql -X -w -h 127.0.0.1 -U "$owner" -d postgres -c 'SELECT 1' >/dev/null 2>&1; then
    echo 'Unexpected password authentication bypass' >&2
    exit 1
fi
echo 'Separate password-authenticated sessions and subsequent-statement revocation: PASS'
RLS_OWNER_PASSWORD="${passwords[$owner]}" RLS_EDITOR_PASSWORD="${passwords[$editor]}" timeout 90s python3 tests/concurrent-revocation.py "$container" "$project"
