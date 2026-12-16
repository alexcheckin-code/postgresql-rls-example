# PostgreSQL row-level security for collaborative projects

A small database-layer engineering study: allow owners, editors and viewers to collaborate without exposing another customer's project rows. PostgreSQL enforces access independently of the interface.

[Engineering case](https://chekin.ru/en/challenges/postgresql-rls/) · [PostgreSQL documentation](https://www.postgresql.org/docs/18/ddl-rowsecurity.html)

## Evidence

The four native SQL files are byte-identical to the original independently reviewed sample and the 0.1.1 candidate. Genuine PostgreSQL 18.7 execution confirmed project isolation, owner/editor/viewer restrictions, denied outsider writes, immutable ownership and task-project linkage, and access revocation for subsequent statements. Three tables use ENABLE and FORCE RLS. The independent reviewer reproduced a uniqueness-error side channel and verified the corrected composite membership key. The reviewer also detected a deliberately permissive task policy. Evidence JSON files contain selected, transcribed execution results, not signed server logs.

## Reproduce the checks

Use a **fresh disposable PostgreSQL 18 cluster** and an empty database with a local test administrator able to create roles and schemas and switch to the test roles. Never use a shared or production cluster: role names are cluster-wide. No application or npm dependencies are required. From the extracted directory, replace `pm_demo_local` with your disposable local database name:

```sh
psql -X -v ON_ERROR_STOP=1 -d pm_demo_local -f tests/replay-author.sql
psql -X -v ON_ERROR_STOP=1 -d pm_demo_local -f tests/replay-independent.sql
```

The audit replay scripts were reconstructed by the reviewer from the tested logic; the exact wrapper files had not been executed separately at the original archive revision. The audit-remediation CI executes both wrappers and validates their embedded SQL against the canonical files. Both include namespace/role collision checks and transaction rollback. Expected author receipt: `author_exact: PASS`, `force: 3`, `hashes_match: true`, `rolled_back: true`. Expected independent receipt: `negative_checks: PASS`, four matching `23503` states, historical mutation `23505` versus `23503`, permissive mutation detected, rollback. Inspect the outsider EXPLAIN output as a known metadata disclosure, not a success criterion for complete confidentiality.

## Scope and limits

This is a database-layer case, not a deployed application or a passed full security audit. Tests use synthetic rows and SET LOCAL ROLE, not separate authenticated LOGIN sessions. Direct arbitrary SQL can disclose counts of filtered rows through query plans. In an application, keep database credentials and arbitrary SQL execution private; verify authorization across real HTTP endpoints. Next.js build, real HTTP and browser tests, concurrent revocation, separate logins and Supabase Auth/PostgREST were not verified in the original archive; see current CI for later database-only checks. The original full application was rejected for public acceptance. This archive intentionally excludes that unaccepted application, private project information and credentials. All four SQL files remain unchanged; the audit evidence pertains to the original version, not independent acceptance of the repaired application.

## Automated verification (audit remediation)

The CI workflow creates a disposable PostgreSQL 18.7 container with no published network ports, runs both replay scripts, checks the embedded SQL against the canonical source files, and tests separate password-authenticated database sessions with distinct credentials, rejects cross-role password use, and tests concurrent revocation under READ COMMITTED and REPEATABLE READ. Its output is current evidence only when the run succeeds at this exact commit. No production cluster is used. PostgreSQL snapshot semantics mean that an existing repeatable-read transaction may retain old access until its transaction ends; this sample does not promise instantaneous revocation of previously visible data. Arbitrary SQL access is outside the confidentiality boundary.

`evidence/original-SHA256SUMS` is the manifest of the original audited archive, not the revised repository. The Git commit identifies the revised files.

## Extended scale verification (2026-12-16)

The manual Extended RLS audit evidence workflow adds a disposable synthetic scale test to the existing authenticated-session and negative checks. In [run 49792544231](https://github.com/alexcheckin-code/postgresql-rls-example/actions/runs/49792544231), 2,000 projects and 100,000 tasks were generated in addition to the existing tiny test fixture. The restricted owner saw precisely 50,001 tasks, the revoked viewer saw none, and all fixtures were rolled back or destroyed with the container. EXPLAIN ANALYZE for the owner's count reported 141.815 ms execution time on that runner. See evidence/extended-audit-2026-12-16.json. This is a single-query synthetic check, not a throughput, concurrent load, production capacity or full application security result.
