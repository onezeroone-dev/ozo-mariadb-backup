# Test audit and official run: ozo-mariadb-backup 1.1.0 (2026-12-06)

Auditor: Contesta. Branch `development` at `6ef33e8`, working tree clean.
Unit and package tests by Linny; restore tests to DeBrA's design.

**Verdict: Green and sound.** Every suite passed on both lab VMs (MariaDB
10.11.19 and 11.8.9), and the headline fixes' tests fail on 1.0.2 for the
right reason. Findings: two restore tests only prove anything when run after
test 4, the README leaves out a unit-test dependency (`bzip2`), and some
error paths have no test.

## The run

| Suite | Command (from `/root/work/ozo-mariadb-backup`) | Host | Exit | Result |
|---|---|---|---|---|
| Unit | `bats tests/unit` (as root) | `ozo-lab-alma10` (AlmaLinux 10.3, bash 5.2.26, Bats 1.11.1, ShellCheck 0.10.0) | 0 | 60/60 pass, 0 skip |
| Unit | `bats tests/unit` (as root) | `ozo-lab-debian13` (Debian 13, bash 5.2.37, Bats 1.11.1, ShellCheck 0.10.0) | 0 | 60/60 pass, 0 skip |
| Unit, clean machine | `bats tests/unit` as non-root in a `debian:13` container with bats, bats-support, bats-assert, shellcheck only | container on Alma | 1 | 29 pass, 31 fail, 1 skip: `bzip2` missing (finding 2) |
| Unit, clean machine | same plus `bzip2` | container on Alma | 0 | 60/60 (1 skip: "MB-7 ... owned by another user", needs root, expected) |
| Integration/restore | `OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration` | Alma (MariaDB 10.11.19) | 0 | 16/16 pass |
| Integration/restore | same | Debian (MariaDB 11.8.9) | 0 | 16/16 pass |
| Test build | `OZO_RPMBUILD_TOPDIR=<scratch> OZO_RPMBUILD_NOSIGN=1 bash ozo-rpmbuild.sh` | Alma | 0 | 1.1.0 el10 RPM; spec 0 errors |
| Package | `bash tests/package/rpm-lifecycle.sh <1.0.2 RPM> <1.1.0 RPM>` (1.0.2 built by me from `652a241`) | Alma | 0 | 19/19 PASS, package left removed |

Lab left as found: only `information_schema mysql performance_schema sys`
databases and the `mariadb.sys`, `mysql`, `root` accounts on both VMs; no
`/root/.my.cnf`; no tmpfs left mounted; no `ozo-mariadb-backup` package.

## Fails on the old code? (spot checks)

Against `652a241:ozo-mariadb-backup.sh` (1.0.2) with testability edits only
(config path from `MARIADB_DUMP_CONFIGURATION`; a `return` guard before
`# MAIN`), via `OZO_TEST_SCRIPT`, scratch copy on Alma:

- "MB-3: the password never appears in any program's arguments": **fails**
  (password found once in argv). Right reason.
- "M3: a failed dump exits 1 ...": **fails** ("command succeeded, but it was
  expected to fail"). Right reason.
- "M3: a dump without the trailer ...": **fails**.
- "M2/S1: dumps use utf8mb4 ...": **fails**.

Linny's claims hold for password in argv, failed dump reported as success,
and utf8mb4.

## Findings

1. **Fragile / hollow in isolation** `tests/integration/restore.bats:184-194`
   (tests 5 and 6). They read `ozo_it_main` without restoring it, so they
   only prove the round trip when test 4 ran first and restored over the
   fixture. **Verified:** with the dump changed to `utf8` (utf8mb3) in a
   scratch copy, `-f "^(5|6) "` passed both; `-f "^(4|5) "` failed both. In a
   full run they're meaningful. Fix: have tests 5 and 6 restore into their
   own scratch database (as test 7 does) and query that. DeBrA's design, so
   DeBrA should confirm; Linny edits.
2. **Missing documentation (broken on a clean machine):** the unit tests need
   `bzip2` (and GNU `stat` and `touch -d`), but README "Testing" and
   KNOWLEDGE.md list only Bats, its libraries and ShellCheck. Without `bzip2`,
   31 of 60 fail. Add it to the list (Linny, then Commela for the README).
3. **Fragile** `tests/integration/restore.bats:256-274` (test 13, "sampled"):
   polls `/proc/*/cmdline` every 50 ms; a fast dump of the small fixture can
   finish between samples, so a leak could go unseen. Unit test "MB-3" is the
   deterministic guard and fails on 1.0.2, so this is a note: keep 13 as a
   real-system check, don't rely on it alone. Linny.
4. **Missing** (paths with no test, `ozo-mariadb-backup.sh` line of the
   message in brackets): user or password containing a line break (248);
   `MARIADB_DUMP_OPTION_FILE` that doesn't exist (218); `MARIADB_DUMP_DIR`
   unset (267) or not creatable (640); no client binaries (291) or one missing
   (301); "No databases found" (612) and its exit status; log output
   truncation "(further lines omitted)" (54); retention at exactly
   `MARIADB_DUMP_KEEP_DAYS` days and `KEEP_DAYS=0`; the non-InnoDB query
   failing; existing dumps that can't be chmod'ed (176). Each: a config line
   or stub, assert exit status and the `err`/`warning` line. Linny.
5. **Missing (restore coverage, for DeBrA):** a cross-version restore (dump
   on Alma 10.11.19, restore on Debian 11.8.9, fingerprint compare), since
   KNOWLEDGE.md warns about it and both servers are in the lab; and a decision
   on whether the `mysql` system database dump is ever restore-tested (accounts
   and grants; S6 is deferred). DeBrA designs, Linny implements.
6. **Note** `tests/unit/lint.bats:30-31`: `grep -c "|${version}|"` and
   `"^# Version    : ${version}$"` treat the dots in the version as regex
   wildcards; use `grep -F` or escape. Harmless today. Linny.
7. **Note** `tests/unit/lint.bats:12`: shellcheck missing gives a skip, not a
   failure. Linny.
8. **Note** `tests/integration/restore.bats:29-36`: opted in but not root, or
   not a lab host, skips everything with exit 0. The host-name guard is a good
   safety; the root check should fail rather than skip once opted in. Linny.
9. **Note:** `REVIEW-2026-12-06-CODE.md` says 50 unit tests; there are 60
   (KNOWLEDGE.md is right). Linny.

## Documented commands

- README and KNOWLEDGE.md unit, integration, package and test-build commands
  work as written (on a lab VM). Neither says how to get `OLD.rpm`; KNOWLEDGE
  points at a leftover file on Alma. I rebuilt 1.0.2 from `652a241` with
  `rpmbuild -bb` on a `git archive` tarball. Worth writing down.
- Unit tests need no database: confirmed in a clean container as non-root
  (with `bzip2` added).

## What I read

In full: `tests/` (all files), README "Testing", KNOWLEDGE.md test sections,
REVIEW-2026-12-06-CODE.md; the script's messages and dump options (sampled,
not every line). Not read: DeBrA's database review in full, the security and
licence reviews. Not checked: EL9 / MariaDB 10.5 (no lab VM), signing.

## Follow-up (Linny, 2026-12-06)

Script unchanged; uncommitted on `development`. Not yet re-audited by Contesta.

1. Fixed: tests 5 and 6 restore into `ozo_it_t5` / `ozo_it_t6`. Each run
   alone passes on 1.1.0; test 5 alone fails with the dump charset changed
   to `utf8`; test 6 alone fails with `--triggers` and `--events` removed.
   DeBrA to confirm the change to her design.
2. Fixed: README "Testing" and KNOWLEDGE.md list `bzip2`, GNU `stat` and
   `touch -d`.
3. Fixed: test 13 labelled supplementary; new 13b wraps every client
   program on PATH and records all arguments (deterministic); fails on 1.0.2.
4. Fixed: 12 unit tests for the listed error paths (line break, missing
   option file, unset and uncreatable dump dir, no clients, missing `tail`,
   no databases, 20-line log cut-off, retention at exactly KEEP_DAYS and
   KEEP_DAYS=0, failed non-InnoDB query, chmod failure on old dumps).
5. Built: test 17 plus `tests/integration/cross-version.sh`; 10.11.19 →
   11.8.9 and back both pass against the source's fingerprints. Open for
   DeBrA: restore test for the `mysql` system database (STATUS.md).
6. Fixed: fixed-string / bracketed version matches in `lint.bats`.
7. Fixed: missing ShellCheck fails.
8. Fixed: opted in but not root fails `setup_file` (exit 1).
9. Fixed: counts in REVIEW-2026-12-06-CODE.md (and KNOWLEDGE, STATUS).
- OLD.rpm: `tests/package/build-old-rpm.sh` (tag/commit or `git archive`
  tarball; refuses CRLF archives).

Runs: unit 72/72 (Alma, Debian); integration 17 + 1 skip (Alma, Debian);
cross-version both ways pass; package 19/19 (Alma).

## Final run (Contesta, 2026-12-06)

Branch `development` at `4b0a3bc`, working tree clean. Re-audit of the
follow-up above (committed in `01bce41`; script unchanged).

**Verdict: Green and sound.** Every suite passed on both lab VMs and in the
clean container; tests 5 and 6 now prove the round trip on their own, 13b
catches a password in argv that test 13 misses, and the cross-version
restore passes both ways.

| Suite | Command | Host | Exit | Result |
|---|---|---|---|---|
| Unit | `bats tests/unit` (root) | `ozo-lab-alma10` | 0 | 72/72, 0 skip |
| Unit | `bats tests/unit` (root) | `ozo-lab-debian13` | 0 | 72/72, 0 skip |
| Unit, clean machine | `bats tests/unit` as non-root in `debian:13` (README's list: bats, helpers, shellcheck, bzip2) | podman on Alma | 0 | 72 ok, 1 skip (MB-7, needs root; expected) |
| Integration/restore | `OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration` | Alma (10.11.19) | 0 | 17/17 + 1 skip (17, needs foreign dumps) |
| Integration/restore | same | Debian (11.8.9) | 0 | 17/17 + 1 skip (17) |
| Integration, opted in as `nobody` | same | Alma | 1 | `setup_file` fails, 0 skip (as intended) |
| Cross-version | `sh tests/integration/cross-version.sh ozo-lab-alma10 ozo-lab-debian13` (workstation) | 10.11.19 → 11.8.9 | 0 | test 1 ok, test 17 ok |
| Cross-version | `sh tests/integration/cross-version.sh ozo-lab-debian13 ozo-lab-alma10` | 11.8.9 → 10.11.19 | 0 | test 1 ok, test 17 ok |
| Package | `build-old-rpm.sh <v1.0.2 archive, core.autocrlf=false> OUT`, test build of 1.1.0, `bash tests/package/rpm-lifecycle.sh OLD NEW` | Alma | 0 | 19/19 PASS, package left removed |

Mutation checks (scratch copies on Alma, via `OZO_TEST_SCRIPT`, each test
run alone with `-f`):

- Unchanged: tests 5 and 6 each pass alone (finding 1 fixed).
- `--default-character-set=utf8`: test 5 alone fails (`F09FA6AC` became
  `3F`). Test 6 passes, as it should.
- `--skip-triggers`: test 6 alone fails (`customer_ai` missing).
- `--events` not added: test 6 alone fails (`e_nightly_noop` missing).
- Password added to the dump's arguments: **13b fails** (password found);
  **test 13 (sampled) still passes**. That confirms finding 3: 13 is
  supplementary only, as it is now labelled.

Remaining (none blocks):

1. **Note:** the follow-up says test 6 fails with `--triggers` and
   `--events` removed. True, but only because of the events: mariadb-dump
   dumps triggers by default, so removing `--triggers` changes nothing. The
   trigger half is proven with `--skip-triggers` (above). Wording in
   KNOWLEDGE.md ("with `--triggers` and `--events` removed, test 6 run alone
   fails") could say so. Linny.
2. **Open, carried:** DeBrA to confirm the change to tests 5 and 6, and the
   `mysql` system-database restore test (STATUS.md).

Lab left as found: only the system databases and `mariadb.sys`, `mysql`,
`root` accounts on both VMs; no `/root/.my.cnf`; no package installed.
