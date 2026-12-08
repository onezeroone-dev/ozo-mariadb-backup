# Status: resume here

Last handoff: 2026-12-07

Version **2.0.0** was released on 2026-12-07 ([v2.0.0](https://github.com/onezeroone-dev/ozo-mariadb-backup/releases/tag/v2.0.0); PR #5, 049796b). It
was prepared as 1.1.0; the human renumbered it 2.0.0 on 2026-12-07 (D9).
Existing configurations keep working.

- **2026-12-06 cycle (D2, D3, D4):** review with DeBrA and PaulBlart, first
  test suite, every confirmed bug fixed: no password on the command line,
  config and dumps 0600, a failed or partial dump fails the run, `utf8mb4`
  with routines, triggers and events. Reviews: [CODE](REVIEW-2026-12-06-CODE.md),
  [DATABASE](REVIEW-2026-12-06-DATABASE.md),
  [SECURITY](REVIEW-2026-12-06-SECURITY.md),
  [LICENCE](REVIEW-2026-12-06-LICENCE.md), [TESTS](REVIEW-2026-12-06-TESTS.md).
- **2026-12-07, the human's decisions (DeBrA):** log tag
  `ozo-mariadb-backup` (D5); socket authentication is the default for new
  installs, password kept as an option (D6: unset `MARIADB_DUMP_AUTH` means
  password when a user or password is set, otherwise socket, so 1.0.x
  configs need no edits); an open dump directory is made 0700 (D7); a
  `flock` lock (D8). Finding: before MariaDB 11.6 a dedicated
  `unix_socket AS 'root'` account can't log in, so on EL9 and EL10 socket
  mode means database root over the socket.

**Contesta's official run (2026-12-07): Green and sound.** Unit 90/90 on
AlmaLinux 10 and Debian 13 (clean non-root container: 89 + 1 root-only
skip); restore integration 21 + 1 skip on MariaDB 10.11.19 and 11.8.9;
cross-version restore both ways; package lifecycle 19/19 (1.0.2 to the new
build). Mutation checks 16 of 17 killed; DeBrA then added the missing test
(PASS without USER stays password mode), which kills the 17th: unit 91/91
on both VMs. Package lifecycle rerun after the renumbering: 19/19.

## Blocker

None. The RPM build waits on the human (steps 1 and 2).

## Next steps

0. **Packaging defect in the published 2.0.0 RPM (found 2026-12-07):**
   `/usr/share/doc/ozo-mariadb-backup` and `/usr/share/licenses/ozo-mariadb-backup` are packaged
   0775 (`rpm -qlvp` on the published EL10 RPM). Cause: the build host's
   deliberate default ACL on `/srv/rpmbuild`, and the spec has no
   `%defattr`. rpmlint didn't catch it because `ozo-rpmbuild.sh` lints only
   the spec, not the built RPM. Fix as ozo-rdiff-backup 2.0.1 (D9): add
   `%defattr(-,root,root,0755)` as the first line of `%files` (the team
   standard, `claude/knowledge/linux-pitfalls.md`), lint the built RPM too,
   add the default-ACL regression test, release 2.0.1. Awaiting the human's
   go-ahead. The human builds by pulling `main` and running
   `./ozo-rpmbuild.sh`.

1. **Decided (D10, 2026-12-07):** DeBrA's two additions stay.
2. **Build the RPMs:** download and extract the v2.0.0 release tarball on
   each RPMBuild host (EL9 and EL10) and run `bash ozo-rpmbuild.sh` (first real
   run of the rewritten script and its signing path: watch the first one).
   Copy the spec to `~/Git/Orchestrator/ozo-rpmbuild/SPECS/`.
- Advisory GHSA-qcr8-8333-cvhp published 2026-12-07 with the release.

## Done but unverified

- EL9 (MariaDB 10.5) and MySQL (`auth_socket`): no lab machine.
- Which EL9 package provides `/usr/bin/flock` (Required by path).
- `ozo-rpmbuild.sh` with signing on the real build hosts.

## Open questions

- Deferred, each visible to operators: drop `--flush-logs` (S2); portable
  `--system=users` accounts file (S6); `--lock-tables` fallback (S5); a
  systemd timer; a restore test for the `mysql` system database (needs a
  scratch server).
