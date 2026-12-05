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

- [~] **M1: Understand the project**: read every file, record architecture,
  behaviour and open questions. First pass done 2026-12-04 (KNOWLEDGE.md); open
  questions in STATUS.md await the human. Plan:
  [plans/ozo-mariadb-backup-onboarding-plan-1.md](plans/ozo-mariadb-backup-onboarding-plan-1.md), section 1.
- [ ] **M2: Initial code review**: Linny reviews script, spec, cron, config and
  build script (shellcheck, rpmlint, error handling, restore path, scheduling,
  logging), grouped must fix / should fix / consider; PaulBlart reviews
  credential handling. Plan section 2.
- [ ] **M3: Comments and documentation pass with Commela**: comments and README
  reviewed, restore procedure documented, README credits added. Plan section 3.
- [ ] **M4: Automated test suite**: missing today, so CRITICAL. Bats unit tests
  with stubs, `shellcheck`, RPM install/upgrade/remove test, and a real
  dump-and-restore test. Plan section 4.

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-mariadb-backup-onboarding-plan-1.md` | Draft | Written by Linny 2026-12-04; awaiting the human's approval. |
