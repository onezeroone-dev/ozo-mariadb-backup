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

0. **2.0.1 released 2026-12-07** ([v2.0.1](https://github.com/onezeroone-dev/ozo-mariadb-backup/releases/tag/v2.0.1), PR #6). Built and published by the human on 2026-12-07; the 2.0.0 RPMs were removed from the public server as superseded. The human builds by pulling `main` and running `./ozo-rpmbuild.sh`.
   **2.0.1 (2026-12-07, D11):** the published 2.0.0 RPM had 0775
   `/usr/share/doc/ozo-mariadb-backup` and `/usr/share/licenses/ozo-mariadb-backup`, caused by the build
   hosts' deliberate default ACL on `/srv/rpmbuild`. Fixed with
   `%defattr(-,root,root,0755)`; `ozo-rpmbuild.sh` now also lints the built
   RPM (filters in `ozo-mariadb-backup.rpmlintrc`, each deliberate); the package test
   applies a default ACL as a regression test. **Contesta 2026-12-07: Green
   and sound**: unit 94/94 on ozo-lab-alma10 and ozo-lab-debian13,
   package test 23/23 on EL10 and EL9 (new runner `tests/package/run-package-test.sh`); the tests fail on 2.0.0 and on 2.0.1 without `%defattr`;
   the built-RPM lint stops the build before signing.
   Follow-ups from Contesta's run:
   - `tests/unit/lint.bats:17-20`: add `tests/package/run-package-test.sh` to the shellcheck list (it passes shellcheck `-x` by hand, but the suite doesn't guard it). Linny.
   - Optional: build the new RPM in an EL9 container too (`run-package-test.sh:47` builds on EL10 only), and keep an unfiltered rpmlint check with its own allow-list, as ozo-znap-and-zhip and ozo-virt-install do. Linny.
0b. **Next pass (the human, 2026-12-07; not urgent):** the RPM build warns
   that `GPL-2.0-only` is not a valid licence. **Hypothesis**, not checked:
   it's EL9's rpmlint 1.x, whose licence list predates SPDX identifiers
   (EL10's rpmlint 2.x and Fedora use SPDX). Find which host warns and the
   exact message, then either filter it in `ozo-mariadb-backup.rpmlintrc` for 1.x only or
   use the identifier each release expects; keep the licence itself
   GPL-2.0-only. Linny, with Lawra on the wording.
1. **Decided (D10, 2026-12-07):** DeBrA's two additions stay.
2. **Done 2026-12-07:** the human built the 2.0.0 RPMs on both RPMBuild VMs (pull `main`, `./ozo-rpmbuild.sh`; not from a release tarball) and published them.

## Done but unverified

- EL9 (MariaDB 10.5) and MySQL (`auth_socket`): no lab machine.
- Which EL9 package provides `/usr/bin/flock` (Required by path).
- `ozo-rpmbuild.sh` with signing on the real build hosts.

## Open questions

- Deferred, each visible to operators: drop `--flush-logs` (S2); portable
  `--system=users` accounts file (S6); `--lock-tables` fallback (S5); a
  systemd timer; a restore test for the `mysql` system database (needs a
  scratch server).
