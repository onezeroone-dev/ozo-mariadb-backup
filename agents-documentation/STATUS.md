# Status: resume here

Last handoff: 2026-12-07

Version **1.1.0** is finished on `development`, not merged or released. The
2026-12-06 cycle (decisions D2, D3 confirmed by the human, D4) did the M2
review with DeBrA and PaulBlart, fixed every confirmed bug, added the first
test suite, and had Lawra (licence), Commela (docs, `SECURITY.md`, restore
procedure) and Contesta (tests) review it. The password no longer appears on
the command line (temporary 0600 option file); config and dumps are 0600; a
failed or partial dump fails the run; dumps are `utf8mb4` with routines,
triggers and (when the account may) events. Opt-in settings
`MARIADB_DUMP_AUTH=socket` and `MARIADB_DUMP_OPTION_FILE` make it a minor
bump. Reviews: [CODE](REVIEW-2026-12-06-CODE.md),
[DATABASE](REVIEW-2026-12-06-DATABASE.md),
[SECURITY](REVIEW-2026-12-06-SECURITY.md),
[LICENCE](REVIEW-2026-12-06-LICENCE.md), [TESTS](REVIEW-2026-12-06-TESTS.md).

**Contesta's final run (2026-12-06): Green and sound.** Unit 72/72 on
AlmaLinux 10 and Debian 13 (clean non-root container: 72, 1 root-only skip);
restore integration 17 + 1 skip on MariaDB 10.11.19 and 11.8.9; cross-version
restore 10.11 ↔ 11.8 both ways; package lifecycle 19/19 (1.0.2 → 1.1.0).
Commands: README "Testing" and KNOWLEDGE.md.

**2026-12-07 (the human's decisions):** log tag renamed to `ozo-mariadb-backup` (D5).
Unit suites rerun on AlmaLinux 10 and Debian 13 (all pass; the new tests
fail on the previous code); journal-reading integration tests rerun on the
lab. Contesta audited and reran them: **Green and sound**.

## Blocker

None. Release waits on the human (step 3).

## Next steps

1. **DeBrA:** confirm the redesign of restore tests 5 and 6 (each restores
   into its own scratch database) and that test 17 compares against the
   source's fingerprints (a restored routine keeps the source's
   `collation_connection`); decide whether the `mysql` system database gets a
   restore test. Small fix for Linny while there: KNOWLEDGE.md says test 6
   fails "with `--triggers` and `--events` removed"; it's the events that do
   it (mariadb-dump dumps triggers by default; Contesta proved the trigger
   half with `--skip-triggers`).
2. **The human:** the open questions below, and whether to publish a GitHub
   security advisory for 1.1.0 (Lawra recommends it: the old version exposed
   the backup password and dumps with every account's password hash).
3. **Release:** run `merge-release` (1.1.0). Then copy the spec to
   `~/Git/Orchestrator/ozo-rpmbuild/SPECS/` and build on both RPMBuild hosts
   with `bash ozo-rpmbuild.sh` (first run of the rewritten script and its
   signing path on the real hosts: watch it). Release notes: CHANGELOG's
   security paragraph and the `GRANT TRIGGER, EVENT` step for existing accounts.

## Done but unverified

- EL9 (MariaDB 10.5) and MySQL: no lab machine; untested.
- `ozo-rpmbuild.sh` with signing on the real build hosts.

## Open questions

- Socket authentication as the default for **new** installs (DeBrA's
  preference)? D3 kept password authentication.
- Deferred, each visible to operators: drop `--flush-logs` (S2); portable
  `--system=users` accounts file (S6); `--lock-tables` fallback (S5); `flock`
  against overlapping runs; a systemd timer.
- An existing dump directory others can open gets a warning, not a
  `chmod 0700` (D4). Change it?
