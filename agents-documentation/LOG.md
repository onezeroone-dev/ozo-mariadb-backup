# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-07 (release 2.0.1)

Agents: the consultant (merge-release).

- Squash-merged PR #6 into `main` (fe02fad) and released [v2.0.1](https://github.com/onezeroone-dev/ozo-mariadb-backup/releases/tag/v2.0.1), approved by the human. `development` rebuilt from the new `main`.
- Next: the human builds and publishes the RPMs (STATUS step 0).

## 2026-12-07 (2.0.1: doc-directory modes)

Agents: the consultant (coordination, handoff), Linny (fix, built-RPM lint, regression test), Commela (wording), Contesta (official run and audit).

- The published 2.0.0 RPM had 0775 doc and licence directories (default ACL on the build hosts' `/srv/rpmbuild`); rpmlint missed it because only the spec was linted. Fixed as ozo-rdiff-backup 2.0.1 did (D11); version 2.0.1.
- Contesta: Green and sound (unit 94/94; package test 23/23 on EL10 and EL9 (new runner `tests/package/run-package-test.sh`)).

## 2026-12-07 (release 2.0.0)

Agents: the consultant (merge-release).

- Squash-merged PR #5 into `main` (049796b) and released [v2.0.0](https://github.com/onezeroone-dev/ozo-mariadb-backup/releases/tag/v2.0.0), approved by the human. Published advisory GHSA-qcr8-8333-cvhp (< 2.0.0, patched 2.0.0). `development` rebuilt from the new `main`.
- Next: build the RPMs on both RPMBuild hosts (STATUS).

## 2026-12-07, later (the human's answers to the open questions; consultant's handoff)

Agents: the consultant (coordination, commits, package reruns), DeBrA (D6-D8, restore-test confirmations, missing test), Commela (docs pass, 2.0.0 renumbering), Contesta (audit and official run).

- Done: the human's decisions D5-D9 (log tag; socket auth default with password kept; dump directory 0700; flock; 2.0.0); draft advisory GHSA-qcr8-8333-cvhp.
- Contesta: Green and sound (unit 90, integration 21+1 skip on 10.11 and 11.8, cross-version both ways, package 19/19); DeBrA added her missing test (unit 91); package rerun after the renumbering 19/19.
- Nothing merged or released; open questions for the human are in STATUS.md.

## 2026-12-07 (the human's cross-repo decisions)

Agents: the consultant (changes, commits), Contesta (audit and official run).

- The human decided: rename the log tags, refuse unsafe configuration files in every tool, and say "no Debian package yet". The log tag is now `ozo-mariadb-backup` (D5); `journalctl -t` finds it; README, CHANGELOG and spec updated.
- New unit test fails on the previous code. Contesta: units 73/73 on AlmaLinux 10 and Debian 13, journal-reading integration tests rerun; **Green and sound**.

## 2026-12-06 (development cycle to 1.1.0; consultant's handoff)

Agents: the consultant (coordination, commits), Linny (lab set-up, review, tests, fixes), PaulBlart (security review), DeBrA (database review, restore-test design), Lawra (licence review), Commela (docs pass), Contesta (test audit and final run).

- The human approved the onboarding plan and asked for review, failing tests and fixes in one cycle, working independently (D2); no live deployments exist.
- Added `.gitattributes` (`* text=auto eol=lf`): the Windows checkout had turned LF into CRLF.
- Sequence: PaulBlart and DeBrA review → Linny review, tests, fixes → Lawra → Commela → Linny lab-verifies README claims and unifies `ozo-rpmbuild.sh` switches → Contesta audit → Linny fixes her findings → Contesta final run: Green and sound.
- Not released; see STATUS.md for the release steps and the human's open questions.

## 2026-12-06 (fixes after Contesta's test audit)

Agents: Linny (for the consultant).

- Fixed every finding in REVIEW-2026-12-06-TESTS.md; the script is unchanged. Restore tests 5 and 6 restore into their own scratch databases (each shown to fail alone on broken code); test 13 labelled supplementary and new 13b records every client call (fails on 1.0.2); 12 unit error-path tests; `lint.bats` fails without ShellCheck and matches the version as a fixed string; opted in but not root now fails.
- New `tests/package/build-old-rpm.sh` (OLD.rpm from a commit or a `git archive` tarball) and `tests/integration/cross-version.sh` with test 17 (DeBrA): 10.11.19 ↔ 11.8.9 pass both ways against the source's fingerprints; routines keep the source's `collation_connection`.
- Docs: README Testing and KNOWLEDGE.md (`bzip2`, OLD.rpm, cross-version), stale counts in the code review and STATUS.
- Tests: unit 72/72 on Alma 10 and Debian 13 (clean container: 72, 1 skip); integration 17 + 1 skip on both; package 19/19 on Alma.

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
