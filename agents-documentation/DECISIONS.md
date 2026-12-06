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
