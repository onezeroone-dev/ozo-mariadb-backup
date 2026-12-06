# Status: resume here

**Update 2026-12-06 (Linny, after Contesta's test audit):** uncommitted
changes on `development` for the consultant to commit; see the top LOG.md
entry. Every finding of [REVIEW-2026-12-06-TESTS.md](REVIEW-2026-12-06-TESTS.md)
is fixed (status at the end of that file). Tests now: unit 72/72 on both
VMs; integration 17 pass + 1 skip (test 17, cross-version) on both;
cross-version 10.11 ↔ 11.8 pass both ways; package 19/19 on Alma. Script
unchanged. Mark the new scripts executable when committing:
`git add --chmod=+x tests/package/build-old-rpm.sh tests/integration/cross-version.sh`.
Open question for DeBrA: should the `mysql` system database dump get a
restore test (accounts and grants; tied to the deferred S6)?

**Update 2026-12-06 (Linny, pre-audit pass, after Commela's docs commit):** uncommitted changes on `development` for the consultant to commit; see the top LOG.md entry. `ozo-rpmbuild.sh` test switches are now the same in all four OZO Systems Automation repos (`OZO_RPMBUILD_TOPDIR`, `OZO_RPMBUILD_NOSIGN=1`; see KNOWLEDGE.md). Next: Contesta's official audit and run.

Last update: 2026-12-06 (Linny, development cycle; not yet handed off or
committed: the consultant commits)

Version **1.1.0** on `development`: M2 review written
([REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md)), the test suite
exists (M4), and DeBrA's and PaulBlart's this-cycle findings are fixed (M5),
under D2 and D3. Backwards compatible: existing configs (USER/PASS), the cron
schedule, dump directory and dump file names keep working; new settings
`MARIADB_DUMP_AUTH` and `MARIADB_DUMP_OPTION_FILE` are opt-in.

Test results 2026-12-06 (Linny's runs after Contesta's audit; her audited run was 60/60 and 16/16):

| Suite | ozo-lab-alma10 (MariaDB 10.11.19) | ozo-lab-debian13 (MariaDB 11.8.9) |
|---|---|---|
| `bats tests/unit` | 72/72 | 72/72 |
| `OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration` | 17 + 1 skip (test 17) | 17 + 1 skip (test 17) |
| `sh tests/integration/cross-version.sh` (test 17) | source, both ways | target, both ways: pass |
| `tests/package/rpm-lifecycle.sh` 1.0.2 → 1.1.0 | 19/19 | n/a (RPM) |

Against 1.0.2 (testability changes only): 32 of 46 unit behaviour tests and
15 of 16 integration tests fail; see the review for which and why.

## Next steps

1. The consultant commits. Mark the new scripts executable in git:
   `git add --chmod=+x tests/integration/helpers/fingerprint.sh
   tests/package/rpm-lifecycle.sh` (the tests call them with `bash`, so this
   is tidiness, not a blocker).
2. Contesta audits and runs the suite (code is maturing: all findings fixed).
3. Commela: docs pass (M3): restore procedure (DeBrA's text), README polish,
   `SECURITY.md`, Acknowledgements, comments. See "For Commela" in the
   review hand-off.
4. Done 2026-12-06: Lawra replaced LICENSE with the FSF's current GPLv2
   text (EL10 rebuild: no `incorrect-fsf-address`), unified the script
   header and reviewed the CHANGELOG security wording.
5. The human: enable GitHub private vulnerability reporting (C-2); decide
   the open questions below; build and sign on the EL9 and EL10 build hosts
   with `ozo-rpmbuild.sh` (EL9/MariaDB 10.5 is untested).
6. Keep the spec copy in `ozo-rpmbuild/SPECS/` in step (it is still 1.0.2).

## Open questions for the human

- For DeBrA (2026-12-06, from Contesta's audit): should the `mysql` system
  database dump ever be restore-tested (accounts and grants)? It is dumped
  every night, but restoring it over a live server replaces its accounts;
  the answer is tied to the deferred S6 (portable accounts file).

- Socket authentication as the default for **new** installs (DeBrA's
  preference)? D3 kept password; a one-line change in the shipped config.
- Drop `--flush-logs` (DeBrA S2)? D3 kept it.
- Opt-in `--system=users,...` portable accounts file (DeBrA S6), `--lock-tables`
  fallback for non-InnoDB databases (S5), `flock` against overlapping runs,
  a systemd timer, a journald-friendly log tag: all deferred, each needs a
  decision because operators would see it.
- An existing dump directory that others can open is warned about, not
  changed (it may be shared). Should the script `chmod 0700` it instead
  (PaulBlart's suggestion)?

## Done but unverified

- EL9 (MariaDB 10.5) and MySQL: not tested; no lab VM.
- `ozo-rpmbuild.sh` on the real build hosts (signing path): not run; the lab
  build used `OZO_RPMBUILD_NOSIGN=1` (was `OZO_RPMBUILD_SIGN=0`) and `OZO_RPMBUILD_TOPDIR`.
