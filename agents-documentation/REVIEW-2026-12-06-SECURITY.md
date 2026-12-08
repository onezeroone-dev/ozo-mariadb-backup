# Security review: ozo-mariadb-backup (2026-12-06)

Reviewer: PaulBlart. Branch `development`, script version 1.0.2. Reading-only
review; no lab machines used. DeBrA reviews the database side in parallel;
this review covers the threat, she covers what MariaDB supports. Line numbers
refer to `ozo-mariadb-backup.sh` unless another file is named.

## Scope and method

- Read in full: `ozo-mariadb-backup.sh`, `ozo-mariadb-backup` (cron),
  `ozo-mariadb-backup.conf`, `ozo-mariadb-backup.spec`, `ozo-rpmbuild.sh`,
  `README.md`, `agents-documentation/KNOWLEDGE.md`, onboarding plan 2.4–2.5.
- Ran: `shellcheck` 0.10.0 (WSL Debian), `-S warning`: exit 1, only SC1090
  (non-constant `source`). Clean otherwise, which says more about shellcheck's
  blind spots than about the script.
- Ran: `git log --all -p` grep for passwords, `IDENTIFIED BY`, keys: only the
  `****************` placeholders. No real secret in history. gitleaks not
  installed.
- Ran: `gh api .../private-vulnerability-reporting`: `false`; no `SECURITY.md`.
- Not checked: real file modes under cron (inferred below), whether
  `mysqldump` accepts `--` as end of options, MariaDB CVEs (server version
  comes from the distribution).

## Threat model

- **Assets:** every database on the host, including the `mysql` system
  schema (account password hashes); the backup account's password; the dumps.
- **Attackers:** (1) any unprivileged local account or compromised service on
  the database host (on a typical web+DB host: the web server user after an
  application bug); (2) a database user with global `CREATE`; (3) a local
  user on the build host.
- **Key point:** the backup account can `SELECT` everything, so its password
  and the dump files are each worth as much as all the data.

## Findings

### MB-1 High: dumps are world-readable, including all account password hashes

- **Where:** line 41 (`mkdir -p` the dump dir, no mode), line 122 (dump
  created by shell redirect), line 125 (`bzip2` keeps the mode); no `umask`
  anywhere. `MARIADB_DUMP_SKIP_DB` skips only `information_schema` and
  `performance_schema`, so the `mysql` schema is dumped.
- **Weakness:** CWE-732, CWE-276, CWE-532-adjacent.
- **Attack:** under cron's default umask 022 (from memory for cronie on EL),
  `/var/lib/mysql-dump` is 0755 and each `.sql.bz2` is 0644. Any local
  account (the `apache` user after a web bug, say) reads every database and
  `mysql.global_priv` hashes for offline cracking. A failed dump also leaves a
  0644 uncompressed `.sql` behind (line 138–141). When OZO Rdiff Backup pulls
  `/var`, the modes travel to the backup server too (see its RB-1).
- **Status:** **Inferred** (KNOWLEDGE agrees); confirm with `stat` after a
  cron run in the test VM.
- **Fix (this cycle, Linny):** `umask 077` at the top; create the dump
  directory 0700, and on each run `chmod 0700` it and `chmod 0600` existing
  dumps; delete partial `.sql` files on failure. **Compatible:** yes, unless
  an operator relies on a non-root process reading the dumps; say so in the
  CHANGELOG.
- **Test:** run the script with stubbed `mysql`/`mysqldump` under umask 022;
  assert the directory is 0700 and the dump 0600. Fails today.

### MB-2 High: the backup password is world-readable, and upgrades overwrite it

- **Where:** spec line 31: `%attr (0644,root,root) /etc/ozo-mariadb-backup.conf`
  (no `%config(noreplace)`).
- **Weakness:** CWE-256 / CWE-732 (password in a world-readable file);
  availability.
- **Attack:** any local account reads `MARIADB_DUMP_PASS` and then reads every
  database through the backup account. Separately, because the file isn't
  `%config`, `dnf upgrade` replaces the operator's edited config with the
  placeholder, and every nightly dump fails from then on (silently; MB-5).
- **Fix (this cycle, Linny):** `%attr(0600,root,root) %config(noreplace)`.
  On upgrade from 1.0.2, rpm should keep an edited file because the new
  package marks it `noreplace`; whether it also applies the new 0600 mode to a
  kept file I'm not sure, so add a `chmod 0600` in `%post` (if the file exists)
  and have the script warn if the file is group- or world-readable. **Verify the
  upgrade in the lab:** install 1.0.2, edit the password, upgrade, check
  content and mode. **Compatible:** yes; it fixes an existing upgrade break.
- **Test:** script-side check for a readable config (warning logged); spec
  upgrade checked manually in the lab (rpm behaviour isn't unit-testable).

### MB-3 Medium: the password is on the command line

- **Where:** lines 106 and 122: `-p${MARIADB_DUMP_PASS}`.
- **Weakness:** CWE-214 (sensitive information in process arguments).
- **Attack:** any local user polling `/proc/*/cmdline` while `mysql` or
  `mysqldump` starts can read it. The MariaDB clients overwrite the argument
  in memory soon after start (from memory, unverified), which narrows the
  window but doesn't close it; the script runs `mysqldump` once per database,
  so there are many windows each night. Unquoted, a password containing a
  space or `*` also breaks or glob-expands.
- **Fix (this cycle, Linny with DeBrA):** write a temporary option file with
  `mktemp` under `umask 077` (`[client]` `user=` / `password=`), pass
  `--defaults-extra-file=FILE` as the **first** option, delete it with a
  `trap`. **Compatible:** yes; the config keeps the same variables.
- **Design option (for the human, via DeBrA):** the script already runs as
  root, so `unix_socket` authentication as root (default for
  `root@localhost` on current MariaDB, per DeBrA to confirm) removes the
  stored password altogether. Compatible if it's opt-in: for example, an empty
  `MARIADB_DUMP_PASS` means "use the socket", which needs the validation at
  line 62 relaxed for that variable.
- **Test:** stub `mysqldump` that records its argv; assert the password isn't
  in it. Fails today.

### MB-4 Medium: database names reach `mysqldump` and file paths unquoted

- **Where:** line 111 (`for DATABASE in ${DATABASES}`), 114 (`grep -q
  "${DATABASE}"`, substring and regex), 120 (file name), 122 (unquoted
  `${DATABASE}` argument and redirect target), 130 (`find -name` pattern).
- **Weakness:** CWE-88 (argument injection), CWE-22 (path), CWE-20.
- **Attack:** a database user with global `CREATE` can name a database
  `--some-option=value`; it's passed to `mysqldump` as an option, running as
  root. In my reading, one injected option without a database name ends in a
  usage error, and path tricks need a directory that doesn't exist, so I
  don't see a working exploit; **not demonstrated**. It's still the wrong
  trust boundary: database names are data from the server, not configuration.
  Names with spaces split into separate iterations, so such a database is
  never backed up; a name that's a substring of the skip list (`info`,
  `schema`) is skipped silently.
- **Fix (this cycle, Linny):** read names one per line (`while IFS= read -r`),
  quote every use, refuse (and log) names starting with `-` or containing `/`
  or control characters, match the skip list by whole word
  (`grep -qxF` per entry or a Bash array), and end options before the name if
  `mysqldump` supports `--` (check). **Compatible:** yes, except that databases
  wrongly skipped today will start being backed up (an improvement; note in
  CHANGELOG).
- **Test:** stubbed `mysql` returning `--result-file=/tmp/x`, `info` and a
  name with a space; assert none becomes an option and `info` is dumped.

### MB-5 Medium: failures are reported as success

- **Where:** lines 138–141 (failed dump doesn't set `RETURN=1`), 193 (output
  to `/dev/null`), 199 (failure logged at `info`).
- **Weakness:** CWE-778, CWE-390.
- **Failure:** combined with MB-2's upgrade overwrite, a host can lose every
  nightly backup with exit 0 and an `info` line. Restore is when anyone finds out.
- **Fix (this cycle, Linny; success check per DeBrA):** set `RETURN=1`, log
  at `err`, send stderr to the journal. **Compatible:** yes.

### MB-6 Low: the `GRANT` and the README's root-password step

- **Where:** README prerequisites: `GRANT SELECT, RELOAD, LOCK TABLES, SHOW
  VIEW ON *.* ...`, and `mysqladmin -u root password '...'`.
- `SELECT ON *.*` is inherent to a full backup and includes the `mysql`
  schema; `RELOAD` is needed for `--flush-logs`. I see nothing broader than
  the job needs; DeBrA confirms the exact minimum for routines, triggers and
  events on current MariaDB.
- `mysqladmin ... password '...'` puts root's password in argv and shell
  history, and on current MariaDB adds a password route to an account that's
  otherwise socket-only. Fix (Commela, with DeBrA): drop or replace the step
  in the README. Doc-only; compatible.

### MB-7 Low: config sourced as root

Line 60. Root-owned file, so same-trust; with MB-2's 0600 it's fine. Add the
owner/mode check (refuse if not root-owned or writable by others); optional
`KEY=value` parser later. Compatible.

## Shared with the other three repos

### C-1 Medium: predictable build directory lets a local user trojan a signed RPM

`ozo-rpmbuild.sh:8`, `:18`, `:33` (`tar`), `:59` (`rpm --addsign`).
CWE-377/379. Same as in the other repos: `mktemp -d`, `set -euo pipefail`,
`git archive`. Build-only; compatible. Linny.

### C-2 Medium (process): no `SECURITY.md`, private reporting off

**Verified** off via `gh api`. Commela writes it; the human enables reporting.
MB-1 and MB-2 affect anyone who installed the public RPM: consider calling
them out as security fixes in the CHANGELOG and README upgrade notes, and
telling operators to rotate the backup password after upgrading (Lawra on
wording and any disclosure duty).

### No test suite (critical under the global testing standard)

Each fix needs a Bats test with stubbed `mysql`, `mysqldump`, `systemctl` and
`logger`, failing on the current code and passing on the fix.

## Fix in this cycle vs. design change

| ID | Severity | This cycle (compatible) | Design change for the human |
|----|----------|-------------------------|-----------------------------|
| MB-1 | High | `umask 077`; 0700 dir, 0600 dumps; remove partials | — |
| MB-2 | High | Config `0600 %config(noreplace)`; `%post chmod`; script warns | — |
| MB-3 | Medium | Temporary option file via `--defaults-extra-file` | `unix_socket` as root, opt-in |
| MB-4 | Medium | Line-wise read, quote, reject odd names, exact skip match | — |
| MB-5 | Medium | Truthful exit code, `err` level, stderr to journal | — |
| MB-6 | Low | README: drop `mysqladmin password` step | — |
| MB-7 | Low | Owner/mode check before `source` | `KEY=value` parser |
| C-1 | Medium | `mktemp -d` in `ozo-rpmbuild.sh` | — |
| C-2 | Medium | `SECURITY.md`; human enables reporting | — |
