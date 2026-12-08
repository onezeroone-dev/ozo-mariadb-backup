# Plan

## Goal

OZO MariaDB Backup is understood, reviewed and documented by the team; its
known bugs and credential-handling problems are written down with fixes
proposed; and it has an automated test suite (Bats and `shellcheck` with
`mysql`, `mysqldump`, `bzip2` and `systemctl` stubbed, plus a separate real
dump-and-restore test against a throwaway MariaDB) whose command is in the
README and KNOWLEDGE.md. Fixes follow in a later plan once the human has seen
the review.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [x] **M1: Understand the project** (done 2026-12-06; remaining questions for the human are in STATUS.md): read every file, record architecture,
  behaviour and open questions. First pass done 2026-12-04 (KNOWLEDGE.md); open
  questions in STATUS.md await the human. Plan:
  [plans/ozo-mariadb-backup-onboarding-plan-1.md](plans/ozo-mariadb-backup-onboarding-plan-1.md), section 1.
- [x] **M2: Initial code review** (done 2026-12-06:
  [REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md), with DeBrA's and
  PaulBlart's reviews): Linny reviews script, spec, cron, config and
  build script (shellcheck, rpmlint, error handling, restore path, scheduling,
  logging), grouped must fix / should fix / consider; PaulBlart reviews
  credential handling; DeBrA reviews the database side (credentials and
  grants, dump failure handling and correctness, restore testing). Plan
  section 2.
- [x] **M3: Comments and documentation pass with Commela** (done 2026-12-06: README, SECURITY.md, house-style comments, Acknowledgements; Lawra's licence review [REVIEW-2026-12-06-LICENCE.md](REVIEW-2026-12-06-LICENCE.md)): comments and README
  reviewed, restore procedure documented, README credits added. Plan section 3.
- [x] **M4: Automated test suite** (done 2026-12-06: Contesta's final run, Green and sound, [REVIEW-2026-12-06-TESTS.md](REVIEW-2026-12-06-TESTS.md)): written 2026-12-06 (50 unit, 16
  integration, 19-check RPM lifecycle; all pass on Alma and Debian); awaiting
  Contesta's audit. Bats unit tests
  with stubs, `shellcheck`, RPM install/upgrade/remove test, and a real
  dump-and-restore test. Plan section 4.
- [x] **M5: First development cycle** (done 2026-12-06 on `development`,
  version 1.1.0, renumbered 2.0.0 by D9; D2/D3; review table says fixed, deferred or rejected per
  finding): fix the
  credential exposure first. The config holding `MARIADB_DUMP_PASS` is
  installed 0644, the password is passed as `-p...` on the command line where
  `ps` shows it, and dumps are probably world-readable (no `umask 077`). Also
  make the config `%config(noreplace)` so upgrades stop overwriting it. On any
  live server, `chmod 600 /etc/ozo-mariadb-backup.conf` is a stopgap until the
  release. Asked for by the human 2026-12-04. Details: KNOWLEDGE.md and plan
  section 2.
- [x] **M6: The human's 2026-12-07 decisions** (done 2026-12-07: log tag D5, socket auth default D6, dump directory 0700 D7, flock D8, renumbered 2.0.0 D9; Contesta Green and sound)
- [x] **M7: Release 2.0.0** (done 2026-12-07: [v2.0.0](https://github.com/onezeroone-dev/ozo-mariadb-backup/releases/tag/v2.0.0); RPMs built and published by the human)
- [x] **M8: Release 2.0.1** (done 2026-12-07: [v2.0.1](https://github.com/onezeroone-dev/ozo-mariadb-backup/releases/tag/v2.0.1); doc-directory modes, D11; Contesta Green 2026-12-07; `merge-release`, then the human builds and publishes)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-mariadb-backup-onboarding-plan-1.md` | Approved | Written by Linny 2026-12-04; DeBrA added to M2 by the consultant the same day; approved by the human 2026-12-06. |
