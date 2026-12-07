# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agent documentation, plan, later review and
  test work) happens on the `development` branch, not on `main`.
- **Alternatives:** Working on `main`; a per-task feature branch.
- **Why:** Decided by the human on 2026-12-04. It keeps `main` matching what
  has been packaged and released while the team gets to know the project; the
  human squash-merges into `main` when ready.
- **Revisit if:** The human sets a different branching convention for this repo.

## D2: Review, failing tests and fixes in one cycle (2026-12-06)

- **Decision:** The human approved onboarding plan variant 1 (`plans/ozo-mariadb-backup-onboarding-plan-1.md`). The team reviews, writes tests that fail on today's
  bugs, and fixes them in the same development cycle, working independently
  without waiting for the human to read the review first. Version bumps:
  +0.0.1 for fixes only, +0.1.0 if backwards-compatible features are added.
  All work goes to the published `development` branch, so any change can be
  rolled back from git history (the cycle started at `a7a7cfe`).
- **Alternatives:** Review only, with fixes after the human reads the findings
  (the plan's original wording).
- **Why:** Decided by the human on 2026-12-06. No live deployments exist (the
  human, 2026-12-06), so fixes carry no risk to running systems and no
  interim stopgaps are needed.
- **Revisit if:** A fix changes what operators see in a way the human hasn't
  approved; raise it rather than shipping it.

## D3: Compatible choices on DeBrA's operator-visible findings (2026-12-06)

- **Decision (the consultant, under D2's "best educated guess"):**
  - The privilege preflight (DeBrA M1) **warns** and names the `GRANT` to run;
    it doesn't fail the run. Dumps still go ahead.
  - `--flush-logs` (DeBrA S2) **stays**, so binlog rotation at backup time
    is unchanged.
  - Password authentication stays the default; socket authentication and an
    operator-managed option file are opt-in settings (DeBrA M4 modes 2 and 3).
    New settings make this a minor version bump.
- **Alternatives:** fail on missing privileges; drop `--flush-logs`; make
  socket authentication the default for new installs (DeBrA's preference).
- **Why:** Backwards compatibility. Each alternative changes what existing
  operators see, and the human hasn't approved that.
- **Revisit if:** The human prefers any alternative; each one is a small change.
- **Confirmed:** The human reviewed and approved these choices on 2026-12-06.

## D4: Linny's compatibility calls in the 1.1.0 fixes (2026-12-06)

- **Decision (Linny, under D2's best judgement):**
  - `--events` is passed only when the account has global `EVENT`; without
    it `mariadb-dump` fails every dump (verified), so unconditional
    `--events` would break 1.0.x installs on the old grant.
  - An existing dump directory open to other users is **warned about, not
    chmod'ed** (it may be a shared directory); dump files themselves are
    always made 0600.
  - An invalid `MARIADB_DUMP_KEEP_DAYS` still dumps, deletes nothing and
    exits 1 (1.0.2 dumped and silently skipped retention).
  - The config is refused if not owned by the running user (root) or if
    others can write to it; readable by others is only a warning (the
    `%post` fixes the mode on upgrade).
  - Database names containing `/` or a control character are refused (err,
    exit 1); names starting with `-` are dumped, after `--`.
  - The log tag `OZO MariaDB Backup` is unchanged even though journald can't
    index it; the README documents `journalctl SYSLOG_FACILITY=16`.
- **Alternatives:** PaulBlart's `chmod 0700` of the directory; failing the
  whole run on a bad `KEEP_DAYS`; a new log tag.
- **Why:** Each alternative changes something operators see or rely on.
- **Revisit if:** The human prefers an alternative; each is a small change.

## D5: Log tag `ozo-mariadb-backup` instead of `OZO MariaDB Backup` (2026-12-07)

- **Decision:** The syslog tag is the package name, `ozo-mariadb-backup`. Message texts
  are unchanged.
- **Alternatives:** Keep the old tag and document `journalctl -g` (the
  2026-12-06 state).
- **Why:** Decided by the human on 2026-12-07, for all four OZO Systems
  Automation tools. The old tag contains a space, so journald never set
  `SYSLOG_IDENTIFIER` and `journalctl -t` could never find the messages.
  No live deployments exist, so no operator filters break; the CHANGELOG
  and README still tell operators to update searches for the old tag.
  Folded into the unreleased version on `development`.
- **Revisit if:** Never expected; a further rename would break filters.
