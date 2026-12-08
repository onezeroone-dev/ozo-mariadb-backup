# Code review (M2), 2026-12-06 (Linny)

Scope: plan section 2.1: script, spec, cron file, config and build script,
plus the status of every finding in DeBrA's
[REVIEW-2026-12-06-DATABASE.md](REVIEW-2026-12-06-DATABASE.md) and
PaulBlart's [REVIEW-2026-12-06-SECURITY.md](REVIEW-2026-12-06-SECURITY.md).
Under D2 the fixes were made in the same cycle; each item says **fixed**,
**deferred** (why) or **rejected** (why).

Line numbers: "1.0.2:N" is `ozo-mariadb-backup.sh` (or the named file) at
`652a241`; fixes are in 1.1.0 on `development`.

## How this was checked

On `ozo-lab-alma10` (AlmaLinux 10.3, MariaDB 10.11.19, ShellCheck 0.10.0,
rpmlint 2.8.0, bats 1.11.1) and `ozo-lab-debian13` (Debian 13, MariaDB
11.8.9). Throwaway databases and accounts only, all dropped afterwards.

- `shellcheck -s bash ozo-mariadb-backup.sh` (1.0.2): exit 1: SC1090 at :60,
  SC2086 at :106, :122 (4×), :130. `shellcheck -s bash ozo-rpmbuild.sh`: exit
  1: SC2164 at :49, :63; SC2103 at :63.
- `rpmlint ozo-mariadb-backup.spec` (1.0.2): exit 0, 3 warnings
  (no `%check`, no `%build`, Source0 not a URL).
- 1.0.2 RPM built in the lab (`rpmbuild --define "_topdir ..." -bb`), then
  `rpmlint` on it: 4 errors, 7 warnings: `non-standard-executable-perm` and
  `non-readable` (script 0700), `missing-dependency-to-crontabs`,
  `description-line-too-long`, `non-conffile-in-etc` (the config),
  `invalid-license GPL`, `incoherent-version-in-changelog` (1.0.1 vs 1.0.2),
  `summary-ended-with-dot`, `no-url-tag`, `no-documentation`,
  `no-manual-page-for-binary`.
- Probes on Alma 10.11.19 (new in this review): `--events` **without** the
  `EVENT` privilege makes `mariadb-dump` fail (`Couldn't execute 'show events':
  Access denied ... (1044)`, exit 2), so adding `--events` unconditionally
  would break every 1.0.x install on its old grant. `--` before the database
  name works (`-- --result-file=/tmp/x` → `Unknown database`, exit 2, no file
  written). `information_schema.USER_PRIVILEGES` shows **every** account's
  rows to an account with global `SELECT`, so the preflight must filter on
  `GRANTEE`. `logger -t "OZO MariaDB Backup"` (a tag with spaces): journald
  stores no `SYSLOG_IDENTIFIER` and keeps the tag in `MESSAGE`, so
  `journalctl -t` finds nothing; `SYSLOG_FACILITY=16` does.
- RPM upgrade 1.0.2 → 1.1.0 with an edited config, `rpm -U --noscripts`: the
  edited file is kept, the new default goes to `.rpmnew` (0600), and **the
  kept file stays 0644**. So rpm doesn't apply the new mode to a kept config;
  the `%post` `chmod` is needed (answers PaulBlart's MB-2 question).

## Tests (none existed; CRITICAL under the testing standard)

- `bats tests/unit`: 50 tests when this review was written (46 behaviour
  with stubs, 4 static checks including `shellcheck`). **Alma 50/50 pass,
  Debian 50/50 pass.** Now 72 (10 `rpmbuild.bats` tests in the pre-audit
  pass, 12 error-path tests after Contesta's audit); 72/72 on both,
  2026-12-06.
- `OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration`: DeBrA's 16
  restore tests plus 15b (operator option file). **Alma (10.11.19) 16/16
  pass, Debian (11.8.9) 16/16 pass.** Now 18 (13b and the cross-version
  test 17, after Contesta's audit): 17 pass + 1 skip (17) on both,
  2026-12-06; test 17 passes both ways through `cross-version.sh`.
- `bash tests/package/rpm-lifecycle.sh OLD.rpm NEW.rpm`: 19 checks, Alma 10,
  **19/19 pass** (1.0.2 → 1.1.0).
- **Fail-first:** run against 1.0.2 with only the two testability changes
  (`main` guard, config path from the environment):
  - unit: 32 of the 46 behaviour tests fail (numbers 5–10, 13–15, 17–21,
    24–32, 34, 36, 38–42, 44, 45 in `tests/unit/ozo-mariadb-backup.bats`). The
    14 that pass on 1.0.2 guard behaviour that must not change (1–4 happy
    path, no output, log lines, default path; 11 service check; 12 missing
    config; 23 missing password; 35 MySQL client names; 37 skip warning;
    43 retention by age; 46 sourcing), test something 1.0.2 trivially
    satisfies (16: no work dir left, because 1.0.2 makes none; 33: no
    `--events`, because 1.0.2 never passes it), or expect exit 1 that 1.0.2
    also gives for another reason (22).
  - integration, with a simple password (1.0.2 can't log in at all with the
    test's `p w$"'\#;x`, an unquoted-expansion bug): 15 of 16 fail; 14
    (`~/.my.cnf` can't change the account) passes on 1.0.2, because
    `-u`/`-p` on the command line beat `~/.my.cnf`; it guards against the
    `--defaults-extra-file` regression DeBrA found.

## Must fix

| # | Where (1.0.2) | Finding | Status |
|---|---|---|---|
| L-M1 | `ozo-mariadb-backup.spec:31` | Config with the password installed 0644 and not `%config(noreplace)`. | **Fixed** (= MB-2): `%attr(0600,root,root) %config(noreplace)`; `%post` makes an existing file 0600; script warns if readable by others. Lifecycle test 1–3. |
| L-M2 | `:106`, `:122` | Password on the command line (`-p${PASS}`), unquoted: visible in `ps`, and a password with a space or glob character breaks the login. | **Fixed** (= MB-3, M4): temporary 0600 option file in a `mktemp -d` work dir, `--defaults-file` first, removed by an `EXIT` trap. Unit 14–16, integration 13–14. |
| L-M3 | `:41`, `:122`, `:125` | Dumps and a new dump dir world-readable (no umask). | **Fixed** (= MB-1): `umask 077`; existing `*-mysqldump.sql*` made `go-rwx` each run; an existing open directory is warned about, not changed (an operator may use a shared directory). Unit 27–29, integration 3. |
| L-M4 | `:138-141`, `:120` | Failed dump doesn't fail the run; partial `.sql` left with the final-looking name. | **Fixed** (= M3): pipe to `bzip2` with `pipefail` into `.partial`, trailer check, `mv`; partial removed on failure and by the `EXIT` trap. Unit 5–8, integration 1, 8, 16. |
| L-M5 | — | No restore procedure, no restore test. | **Fixed (test)**: DeBrA's restore test is `tests/integration/restore.bats`. **Procedure: for Commela** (DeBrA's text is in her review). |
| L-M6 | — | No automated tests. | **Fixed**: see Tests. |

## Should fix

| # | Where (1.0.2) | Finding | Status |
|---|---|---|---|
| L-S1 | `:122` | `utf8` (utf8mb3). | **Fixed** (= M2). Unit 30, integration 4–5. |
| L-S2 | `:114` | Substring skip match. | **Fixed** (= S4, MB-4): whole-word match. Unit 36–37, integration 2. |
| L-S3 | `:193`, `:199` | Output to `/dev/null`; failure logged at `info`. | **Fixed** (= MB-5): clients' stderr captured and logged (`err` on failure, `warning` on success); the script's own stderr logged as `warning`; stdout still discarded, so cron sends no mail (unit 2). Final failure at `err` (unit 10). |
| L-S4 | `:62`, README | `MARIADB_DUMP_KEEP_DAYS` unvalidated; README called it a count. | **Fixed**: must match `^[0-9]+$`; if not, dumps still run, nothing is deleted, exit 1 (unit 13). README row corrected. |
| L-S5 | spec | `Requires: bash` only; no `%changelog` 1.0.2; no `%license`; `License: GPL`; hard-coded paths; script 0700. | **Fixed**: real `Requires` (bash, bzip2, coreutils, crontabs, cronie, findutils, grep, systemd, util-linux, and file-based rich deps on `mariadb`/`mysql` and `mariadb-dump`/`mysqldump`); `License: GPL-2.0-only`; `URL`; `%build`; `install -D -m`; macros; `%license LICENSE`, `%doc`; `%changelog` 1.0.2 (Sat Aug 01 2026, from CHANGELOG.md) and 1.1.0; script 0755 (no secrets in it). |
| L-S6 | `ozo-rpmbuild.sh:1,5,8,18,39,49,63` | No shebang; `OSRELE=10`; fixed `/var/tmp/$NAME-$VERSION` (C-1); `[[ -f "$SPECPATH/" ]]` never true; `cd` unchecked; errors ignored. | **Fixed** (= C-1): `#!/bin/bash`, `set -euo pipefail`, `OSRELE=$(rpm -E '%{rhel}')` (checked numeric), `mktemp -d` stage with trap, `rm -f` spec/tarball, subshell for `cd ~`. Still copies from the current directory (works from an extracted tarball, no `.git`; verified in the lab from a `.git`-less copy). Tarball now also carries `LICENSE`, `README.md`, `CHANGELOG.md` (needed by `%license`/`%doc`). Test-only knobs: `OZO_RPMBUILD_TOPDIR`, `OZO_RPMBUILD_SIGN=0`; unset, behaviour is the build host's. |
| L-S7 | `:84` | Service hard-coded to `mariadb`. | **Fixed**: any of `mariadb`, `mysqld`, `mysql` active. |
| L-S8 | `:73` | `which` (extra dependency) and `mysql`/`mysqldump` names only. | **Fixed**: `command -v`; prefers `mariadb`/`mariadb-dump`, falls back to `mysql`/`mysqldump` (unit 35). |

## Consider (not done)

- **C-L1 Overlap:** no lock; a run that outlasts 24 h overlaps the next. `flock -n` in the cron line or the script. Low risk; behaviour change to discuss.
- **C-L2 systemd timer** instead of cron (journal, `Persistent=`, sandboxing). Would change the operator-visible schedule file; next major or opt-in.
- **C-L3 Log tag with spaces** (`OZO MariaDB Backup`): journald can't index it (see probes). Changing it would break existing log filters; documented the `SYSLOG_FACILITY=16` query in the README instead. The human's call.
- **C-L4 Man page** (rpmlint `no-manual-page-for-binary`).
- **C-L5 Remaining rpmlint on 1.1.0 RPM** (2 errors, 2 warnings at review; 1 error after the LICENSE change): `non-readable /etc/ozo-mariadb-backup.conf 600` (intended: it holds a password), `dangerous-command-in-%post chmod` (intended, MB-2), `no-manual-page-for-binary`. (`incorrect-fsf-address` in LICENSE, the old FSF postal address, was the second error: Lawra replaced the LICENSE with the FSF's current GPLv2 text, and an EL10 rebuild on 2026-12-06 no longer reports it, leaving 1 error and 2 warnings on the RPM.) Spec lint: 0 errors, 2 warnings (no `%check`, Source0 not a URL).
- **C-L6 `--defaults-file` skips `/etc/my.cnf`.** Handled: `socket`, `host`, `port`, `protocol` are copied from `my_print_defaults client client-server client-mariadb` into the generated file (never `user`/`password`; unit 17). TLS (`ssl-*`) options are not copied; only matters for a remote server, which this script doesn't target.
- **C-L7 Privileges through roles** aren't in `USER_PRIVILEGES`, so the preflight would warn and leave out `--events` for an account that gets `EVENT` only through a default role. Documented in KNOWLEDGE; direct grants are what the README uses.

## DeBrA's findings

| ID | Status |
|---|---|
| M1 triggers/events missing | **Fixed**: `--triggers` always; `--events` only when the account has global `EVENT` (else every dump fails, see probes); preflight **warns** (D3) naming missing `SELECT`, `SHOW VIEW`, `TRIGGER`, `EVENT`, `RELOAD` and the GRANT. `--ignore-table=mysql.event` kept. README GRANT updated; CHANGELOG says to run `GRANT TRIGGER, EVENT`. Unit 31–33, integration 4, 6, 12. |
| M2 utf8 | **Fixed**. |
| M3 partial file, no failure | **Fixed** as designed (`.partial`, `pipefail`, trailer check, `mv`, `--`). `--` verified on 10.11 and 11.8. |
| M4 credentials, three modes | **Fixed**: mode 1 default (USER/PASS → temp option file, her verified escaping, `--defaults-file` first); mode 2 `MARIADB_DUMP_OPTION_FILE` (refused unless owned by the running user, i.e. root, and no group/other bits); mode 3 `MARIADB_DUMP_AUTH="socket"` (`[client] user=root`). Both opt-in (D3). Her socket-by-default recommendation is the human's call (D3 kept password). |
| M5 login failure as "No databases found" | **Fixed**: listing checked, client error logged at `err` (integration 11 sees `1045`). |
| M6 restore procedure/test | Test **fixed**; procedure **for Commela**. |
| S1 dump command | **Fixed**, except `--flush-logs` kept (D3) and `--events` conditional. Dropped `--skip-lock-tables` (redundant with `--single-transaction`) and `--routines=TRUE` (same as `--routines`). Added `--no-tablespaces`. |
| S2 `--flush-logs` | **Rejected for now** per D3: stays (so `RELOAD` stays in the GRANT and the preflight). |
| S3 retention pattern | **Fixed**: anchored timestamp, glob-escaped name, `-maxdepth 1 -type f`, `-delete`; also removes that database's own old `.sql` (1.0.x leftovers) and `.partial` files. Unit 41–43, integration 10. |
| S4 exact skip, `sys` | **Fixed**; `sys` added to the shipped config only (existing configs keep theirs). |
| S5 non-InnoDB warning | **Fixed (warning only)**: one query per run, a `warning` per affected database (`mysql`, `sys` and the schemas excluded). The `--lock-tables` fallback is **deferred** (changes locking; opt-in later). Unit 34. |
| S6 `--system` users file | **Deferred**: a new always-on output file (name, retention, MySQL has no `--system`) is an operator-visible change; propose as opt-in next minor. |
| S7 exact GRANT, 11.x | **Fixed** in README: `SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD` (`LOCK TABLES` not needed with `--single-transaction`). **11.x settled:** on MariaDB 11.8.9 (Debian 13) global `SELECT` still dumps routines; integration 4 (fingerprint incl. routines and parameters) passes with that grant. |
| C1–C7 | **Deferred** (consider-level; C1, C5 belong in the README: for Commela). C7 done (see C-L6). |

## PaulBlart's findings

| ID | Status |
|---|---|
| MB-1 world-readable dumps | **Fixed** (see L-M3). Partials removed. Dir: created 0700; an existing open dir is warned about, not chmod'ed (shared-directory risk). |
| MB-2 config 0644, overwritten on upgrade | **Fixed** and **verified in the lab** (lifecycle test, and `--noscripts` showing why `%post` is needed). |
| MB-3 password in argv | **Fixed**; sampled `/proc/*/cmdline` test catches 1.0.2 and passes on 1.1.0. |
| MB-4 database names | **Fixed**: line-wise read, quoted, `--` before the name (verified), names with `/` or control characters refused with `err` and exit 1 (a name starting with `-` is fine after `--`). Unit 38–40. |
| MB-5 failures as success | **Fixed**. |
| MB-6 README GRANT, `mysqladmin password` | **Fixed** (functional part): GRANT replaced, `mysqladmin ... password` step replaced by `mariadb` as root over the socket. Wording polish: Commela. |
| MB-7 config sourced as root | **Fixed**: refused unless owned by the running user (root) and not group/other-writable; `KEY=value` parser **deferred** (design change). Unit 25–26. |
| C-1 build dir | **Fixed** (L-S6). |
| C-2 SECURITY.md, private reporting | **For Commela** (SECURITY.md) and **the human** (enable private vulnerability reporting). CHANGELOG and README call the security fixes out and tell operators to rotate the password. |
