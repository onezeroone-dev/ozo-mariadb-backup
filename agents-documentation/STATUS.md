# Status: resume here

Last handoff: 2026-12-07

Version **2.0.0** is finished on `development`, not merged or released. It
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

None. Release waits on the human (steps 1 and 2).

## Next steps

1. **The human:** the open questions below.
2. **Release:** run `merge-release` (2.0.0), then build on both RPMBuild
   hosts with `bash ozo-rpmbuild.sh` (first real signing run: watch it).
   Release notes: CHANGELOG's security paragraph and the
   `GRANT TRIGGER, EVENT` step for existing accounts.
3. **Right after the release, publish the advisory** the human approved
   (2026-12-07): draft GHSA-qcr8-8333-cvhp (affected < 2.0.0, patched
   2.0.0), from the repo's Security tab or with
   `gh api -X PATCH repos/onezeroone-dev/ozo-mariadb-backup/security-advisories/GHSA-qcr8-8333-cvhp -f state=published`.

## Done but unverified

- EL9 (MariaDB 10.5) and MySQL (`auth_socket`): no lab machine.
- Which EL9 package provides `/usr/bin/flock` (Required by path).
- `ozo-rpmbuild.sh` with signing on the real build hosts.

## Open questions

- DeBrA added two things the human didn't ask for (recorded under D6 and
  D7): the `MARIADB_DUMP_SOCKET_USER` setting (a least-privilege socket
  account on MariaDB 11.6+ and MySQL; default `root`), and a guard that
  skips the 0700 chmod, with a warning, when the dump directory has the
  sticky bit or holds files other than dumps (so a mistaken
  `MARIADB_DUMP_DIR=/srv` is never chmod'ed). Keep both?
- Deferred, each visible to operators: drop `--flush-logs` (S2); portable
  `--system=users` accounts file (S6); `--lock-tables` fallback (S5); a
  systemd timer; a restore test for the `mysql` system database (needs a
  scratch server).
