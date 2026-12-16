from pathlib import Path

root = Path(__file__).resolve().parents[1]
sources = {
    "r": "tests/roles.sql",
    "i": "migrations/001_native_identity.sql",
    "co": "migrations/002_projects.sql",
    "tst": "tests/rls.sql",
}
for name in ("replay-author.sql", "replay-independent.sql"):
    wrapper = (root / "tests" / name).read_bytes()
    for tag, path in sources.items():
        parts = wrapper.split(f"${tag}$".encode("ascii"))
        if len(parts) != 3 or parts[1] != (root / path).read_bytes():
            raise SystemExit(f"{name}: embedded SQL differs from {path}")
print("8 embedded-source comparisons: PASS")
