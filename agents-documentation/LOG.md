# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-06 (pre-audit pass, after Commela's docs rewrite)

Agents: Linny (for the consultant).

- Pre-audit pass. `ozo-rpmbuild.sh` switches unified across the four repos: `OZO_RPMBUILD_NOSIGN=1` skips signing (only the value `1`), `_topdir` always passed (default `/srv/rpmbuild`, same as the build hosts' `~/.rpmmacros`), `SOURCES`/`SPECS` created if missing, RPM path from `%{dist}`. Here: `OZO_RPMBUILD_SIGN=0` became `OZO_RPMBUILD_NOSIGN=1`; RPM path now `%{dist}` (was `.el<rhel>`); `rpm -E '%{?rhel}'`; `_topdir` always passed; the script now `cd`s to its own directory (it only worked when run from there).
- New `tests/unit/rpmbuild.bats` (10 stub tests); 7 fail on the old script.
- Verified `journalctl -g "OZO MariaDB Backup"` and `SYSLOG_FACILITY=16` on EL10 and Debian 13; `-t` finds nothing.
- Tests: unit 60/60 on Alma 10 and Debian 13; `rpm-lifecycle.sh` 19/19 on Alma (1.0.2 to 1.1.0 built unsigned with the new switch). Integration suite not rerun (nothing it covers changed).

## 2026-12-06 (after Lawra's licence review)

Agents: Linny (for the consultant).

- Rebuilt the RPM on `ozo-lab-alma10` (EL10, rpmlint 2.8.0, unsigned) with Lawra's current GPLv2 LICENSE: `incorrect-fsf-address` is gone.
- C-L5 note in REVIEW-2026-12-06-CODE.md updated (1 error left on the RPM). Spec Version unchanged.
- Tests after the licence and header changes: unit 50/50 on Alma 10 and Debian 13; `tests/package/rpm-lifecycle.sh` 19/19 on Alma (1.0.2 → 1.1.0, failures: 0).

## 2026-12-06 (development cycle, version 1.1.0)

Agents: Linny (briefed by the consultant).

- M2 review (shellcheck, rpmlint on spec and lab-built RPMs, probes on 10.11) in `REVIEW-2026-12-06-CODE.md`; every Linny, DeBrA and PaulBlart finding marked fixed, deferred or rejected.
- Wrote the suite: `tests/unit` (stubs, 50), `tests/integration` (DeBrA's restore design, 16), `tests/package/rpm-lifecycle.sh` (19). Showed 32 unit and 15 integration tests fail on 1.0.2.
- Fixed per D2/D3: option file via `--defaults-file`, opt-in socket and operator option file, `.partial` + trailer check, utf8mb4, triggers and conditional events with a warn-only preflight, exact skip and retention, private modes, config 0600 `%config(noreplace)` with `%post chmod`, spec and `ozo-rpmbuild.sh` cleanup. Version 1.1.0.
- Ran everything on both lab VMs (10.11.19 and 11.8.9); settled DeBrA's 11.x privilege question. Left at: not committed (the consultant commits); Contesta, Commela and Lawra next.

## 2026-12-05 (OZO Linux Lab ready)

Agents: the consultant.

- Orchestrator-level side quest, no work on this repo itself: the human declared the OZO Linux Lab ready, and Linny has root on both lab VMs by key. STATUS.md's note on the lab was updated to match (it had said "forthcoming").

## 2026-12-04

- Agents: consultant, Linny
- Onboarding: Linny read the whole repo (script, spec, cron file, config, build script, README, changelog) and the matching spec in `ozo-rpmbuild`.
- Created `agents-documentation/` and the onboarding plan `plans/ozo-mariadb-backup-onboarding-plan-1.md`; added the agent-documentation block to the repo-root `CLAUDE.md`.
- Found, by reading only, credential exposure (0644 config, password in argv, world-readable dumps), failed dumps reported as success, config overwritten on upgrade, and no test suite. No code changed.
- Left at: plan awaiting the human's approval; lint/test environment not yet chosen.
