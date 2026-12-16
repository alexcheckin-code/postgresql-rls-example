"""Check revocation in independent authenticated sessions in a disposable DB."""
import os
import subprocess
import sys

container, project = sys.argv[1:]
owner = "pm_demo_11111111111141118111111111111111"
editor = "pm_demo_22222222222242228222222222222222"
owner_password = os.environ["RLS_OWNER_PASSWORD"]
editor_password = os.environ["RLS_EDITOR_PASSWORD"]
editor_uuid = "22222222-2222-4222-8222-222222222222"


def command(role, password):
    return [
        "docker", "exec", "-i", "-e", f"PGPASSWORD={password}", container,
        "psql", "-X", "-qAt", "-w", "-v", "ON_ERROR_STOP=1",
        "-h", "127.0.0.1", "-U", role, "-d", "postgres",
    ]


def owner_sql(sql):
    return subprocess.check_output(
        command(owner, owner_password) + ["-c", sql],
        text=True, timeout=20,
    ).strip()


def check_transaction(isolation, expected_after_revoke):
    owner_sql(
        f"INSERT INTO pm.members(project_id,user_id,role) VALUES "
        f"('{project}','{editor_uuid}','editor') ON CONFLICT DO NOTHING"
    )
    process = subprocess.Popen(
        command(editor, editor_password),
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1,
    )

    def query(sql):
        process.stdin.write(sql + "\n\\echo __AUDIT_END__\n")
        process.stdin.flush()
        lines = []
        while True:
            line = process.stdout.readline()
            if not line:
                raise RuntimeError("Editor session terminated unexpectedly")
            if line.strip() == "__AUDIT_END__":
                return "\n".join(lines).strip()
            lines.append(line.strip())

    try:
        query(f"BEGIN ISOLATION LEVEL {isolation};")
        assert query("SELECT count(*) FROM pm.tasks;") == "1"
        owner_sql(
            f"DELETE FROM pm.members WHERE project_id='{project}' "
            f"AND user_id='{editor_uuid}'"
        )
        assert query("SELECT count(*) FROM pm.tasks;") == expected_after_revoke
        if isolation == "READ COMMITTED":
            assert query(
                "WITH u AS (UPDATE pm.tasks SET done=true RETURNING 1) SELECT count(*) FROM u;"
            ) == "0"
        query("ROLLBACK;")
        assert query("SELECT count(*) FROM pm.tasks;") == "0"
        process.stdin.write("\\q\n")
        process.stdin.flush()
        if process.wait(timeout=10) != 0:
            raise RuntimeError("Editor session returned an error")
    finally:
        if process.poll() is None:
            process.kill()
            process.wait(timeout=10)


check_transaction("READ COMMITTED", "0")
check_transaction("REPEATABLE READ", "1")
print("Concurrent revocation: READ COMMITTED PASS; REPEATABLE READ snapshot boundary PASS")
