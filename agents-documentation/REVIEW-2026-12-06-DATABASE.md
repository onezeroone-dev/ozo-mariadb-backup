# Database review, 2026-12-06 (DeBrA)

Scope: plan section 2.5 of
[plans/ozo-mariadb-backup-onboarding-plan-1.md](plans/ozo-mariadb-backup-onboarding-plan-1.md):
everything the script does to and with the database. The host, packaging and
shell style are Linny's; the threat side is PaulBlart's. Where a finding
overlaps theirs, it's kept here only for the database facts.

Line numbers refer to `ozo-mariadb-backup.sh` 1.0.2 on branch `development`
at `5237804`.

## How this was checked

Read the script, config, cron file, spec and README, and the MariaDB
Knowledge Base pages listed under Sources. Then probed the behaviour on the
OZO Linux Lab VM `ozo-lab-alma10` (AlmaLinux 10.3, **MariaDB
10.11.19-MariaDB** from AppStream, `log_bin=0`, `character_set_server=latin1`)
in throwaway databases and accounts, all dropped afterwards. The service was
inactive when I arrived; the probe started it and stopped it again.

Labels: **Verified** = reproduced on 10.11.19 on the lab VM.
**Documented** = MariaDB KB says so, not reproduced. **Inferred** = reasoned.

Not tested: EL9's MariaDB 10.5, MariaDB 11.x (Debian 13 ships 11.8), MySQL.
Privilege rules for routines change in 11.3+ (see S7).

## Summary of what the probes showed

| What | Result | Label |
|---|---|---|
| README's `GRANT SELECT, RELOAD, LOCK TABLES, SHOW VIEW` with the script's exact options | exit 0, **0 triggers and 0 events in the dump**, routine present | Verified |
| `--default-character-set=utf8` (line 122) | `SET NAMES utf8`; after restore, `🦬` (F0 9F A6 AC) became `?` (3F). **Silent data loss** | Verified |
| `GRANT SELECT, SHOW VIEW, TRIGGER, EVENT` + `--single-transaction --routines --triggers --events --default-character-set=utf8mb4 --no-tablespaces` | exit 0; trigger, procedure, event, view all dumped; restore matched `CHECKSUM TABLE ... EXTENDED` for InnoDB and Aria tables and the 4-byte character | Verified |
| `LOCK TABLES` privilege | not needed with `--single-transaction`; needed without it (error 1044, exit 2) | Verified |
| `--flush-logs` without `RELOAD` | fails: it runs `FLUSH /*!40101 LOCAL */ TABLES` (error 1227, exit 2) | Verified |
| `--master-data=2` with binary logging off | fails: error 1381 "You are not using binary logging", exit 2 | Verified |
| Mid-dump failure (an invalid view) | exit 2, **1487 bytes of partial SQL already written**, no `-- Dump completed` trailer | Verified |
| Same failure through `\| bzip2 -c > f` | exit 0 without `pipefail`; exit 2 (`PIPESTATUS=2 0`) with it | Verified |
| `--defaults-extra-file` not the first argument | `unknown variable 'defaults-extra-file=...'`, exit 7 | Verified |
| `--defaults-extra-file` with `~/.my.cnf` containing `user=root` | **`~/.my.cnf` wins**: connected as `root@localhost` | Verified |
| `--defaults-file` with the same `~/.my.cnf` | `~/.my.cnf` ignored | Verified |
| Option-file password escaping | `password="..."` with `\` → `\\` and `"` → `\"` worked for space, `$`, `"`, `'`, `\`, `#`, `;`, `=`, leading/trailing space. Unquoted failed for `#` and leading/trailing spaces | Verified |
| Bash `${p//\\/\\\\}` (bash 5.2.26) | does **not** double the backslash; `bs='\'; ${p//"$bs"/"$bs$bs"}` does | Verified |
| Per-database dump (no `--databases`) | no `CREATE DATABASE`, no `USE` | Verified |
| `mariadb-dump --system=users` alone | works, emits `CREATE USER`/`GRANT` | Verified |
| `root@localhost` on a fresh EL10 install | `IDENTIFIED VIA mysql_native_password USING 'invalid' OR unix_socket` | Verified |
| Dumping `mysql` without `--events` | exit 0, no blocking warning on 10.11 | Verified |

## Must fix

### M1. Triggers and events are silently missing from every dump

- **Where:** `README.md:15` (the GRANT); `ozo-mariadb-backup.sh:122` (no `--events`).
- **What:** `SHOW TRIGGERS` "requires the TRIGGER privilege" (KB), and the
  README's account doesn't have it, so `mysqldump` gets an empty trigger list
  and still exits 0. Events are never requested (`--events` absent), and
  `--ignore-table=mysql.event` also drops them from the `mysql` dump. **Verified**.
- **Why:** a restore produces a database whose business rules are gone, and
  nobody finds out until the restore.
- **Fix:** add `--triggers --events` explicitly to the dump command (S1 has the
  full command), and change the README's account to the GRANT in "Exact
  GRANT" below. Keep `--ignore-table=mysql.event`, so events aren't restored
  twice (once as `CREATE EVENT` from their own database, once as rows of
  `mysql.event`).
- **Upgrade path:** existing accounts need
  `GRANT TRIGGER, EVENT ON *.* TO 'mysql-backup'@'localhost';`. Add a preflight
  check (see M5) so an account without them is reported, not silently
  under-dumped.
- **Backwards-compatible:** yes for the config. The dump gains statements that
  a restore will now create (which is the point). The preflight turns an
  old-grant install from "exit 0, triggers lost" into an error; I'd call that
  a fix, but it is visible to operators, so the consultant should confirm with
  the human.

### M2. `utf8` (utf8mb3) connection character set corrupts 4-byte characters

- **Where:** `ozo-mariadb-backup.sh:122`, `--default-character-set=utf8`.
- **What:** the dump says `SET NAMES utf8`; the server converts `utf8mb4` data
  to utf8mb3 on the way out and replaces 4-byte characters with `?`. Restored
  value `6269736F6E203F` instead of `6269736F6E20F09FA6AC`. **Verified**.
- **Why:** irreversible data loss for emoji and supplementary CJK characters;
  exit code 0.
- **Fix:** `--default-character-set=utf8mb4` (also the documented default, but
  say it explicitly).
- **Backwards-compatible:** yes. utf8mb4 dumps restore on every supported
  MariaDB/MySQL; utf8mb3 and latin1 data is unchanged by a utf8mb4 connection.

### M3. A failed dump leaves a partial file and doesn't fail the run

- **Where:** `ozo-mariadb-backup.sh:120-141` (no `RETURN=1` at 138-141; the
  `.sql` stays at line 120's name).
- **What:** `mariadb-dump` stops at the first SQL error and exits non-zero
  (2 for SQL errors, 7 for a bad option; **Verified**), but it has already
  written output: 1487 bytes in the probe. The file keeps the final name, the
  run exits 0, and the partial `.sql` (no trailer) looks like a dump.
- **Fix:** stream to the compressor under a temporary name, check three
  things, then rename:

  ```bash
  set -o pipefail            # at the top of the script, or inside the function
  FINAL="${MARIADB_DUMP_DIR}/${STAMP}-${DATABASE}-mysqldump.sql.bz2"
  PARTIAL="${FINAL}.partial"
  if "${DUMP_BIN}" "${CRED_ARGS[@]}" "${DUMP_OPTS[@]}" -- "${DATABASE}" 2>"${ERRFILE}" \
         | bzip2 -c > "${PARTIAL}" \
     && bzip2 -dc "${PARTIAL}" | tail -n 1 | grep -q '^-- Dump completed' \
     && mv -f -- "${PARTIAL}" "${FINAL}"
  then
      : # success: log, then run retention for this database only
  else
      rm -f -- "${PARTIAL}"
      # log the first lines of ${ERRFILE} at err; RETURN=1; skip retention
  fi
  ```

  - `CRED_ARGS` must come first: `--defaults-file=...` is rejected anywhere
    else (exit 7, **Verified**).
  - The trailer check needs `--comments` on (the default; don't add
    `--skip-comments`). `--skip-dump-date` would still leave
    `-- Dump completed`, so the regex doesn't include the date.
  - The decompress-and-tail check also proves the `.bz2` is readable end to
    end, so a separate `bzip2 -t` isn't needed.
  - Don't treat non-empty stderr as failure: `mariadb-dump` writes warnings
    there with exit 0. Log stderr at `warning` on success and `err` on failure.
  - `--` before the database name: **not verified** that `mariadb-dump`
    honours it; Linny should check, or drop it (MariaDB names can't usefully
    start with `-` from this script's point of view, but quoting
    `"${DATABASE}"` is required either way).
  - Retention must only run after the `mv`, as today.
- **Backwards-compatible:** yes. Final file names are unchanged
  (`...-mysqldump.sql.bz2`); the `.partial` suffix must not match the
  retention pattern (S3).

### M4. Credentials: passwords on the command line; option file is the MariaDB-supported fix

- **Where:** `ozo-mariadb-backup.sh:106` and `:122` (`-p${MARIADB_DUMP_PASS}`);
  `ozo-mariadb-backup.conf:2`; `README.md:13-16`.
- **What:** client programs mask `-p` in their own `argv` after start-up, but
  there's a window where `ps` and `/proc/<pid>/cmdline` show it (PaulBlart has
  the threat). MariaDB's supported way is an option file.
- **Fix (backwards-compatible design, three modes):**
  1. **Compatibility (default when `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`
     are set, as in every existing config):** at run time, write a temporary
     option file and pass it with `--defaults-file`:

     ```bash
     umask 077
     OPTFILE="$(mktemp /run/ozo-mariadb-backup.XXXXXX)"   # tmpfs; or mktemp in /tmp
     trap 'rm -f -- "${OPTFILE}"' EXIT
     bs='\'
     ESC_PASS="${MARIADB_DUMP_PASS//"$bs"/"$bs$bs"}"
     ESC_PASS="${ESC_PASS//\"/"$bs\""}"
     printf '[client]\nuser="%s"\npassword="%s"\n' "${MARIADB_DUMP_USER}" "${ESC_PASS}" > "${OPTFILE}"
     CRED_ARGS=( "--defaults-file=${OPTFILE}" )
     ```

     - `printf` is a Bash builtin, so the password never appears in any
       process's arguments.
     - The escaping is exactly what was verified: wrap in double quotes,
       `\` → `\\`, `"` → `\"`. Don't use `${p//\\/\\\\}`: on Bash 5.2.26 it
       leaves the backslash single (**Verified**).
     - `[client]` is read by both `mariadb` and `mariadb-dump` (and
       `mysql`/`mysqldump`), so one file serves both calls.
     - **Use `--defaults-file`, not `--defaults-extra-file`.** The extra file
       is read *before* `~/.my.cnf`, and later settings win: with a
       `/root/.my.cnf` that sets `user=root`, the probe connected as root and
       ignored the extra file (**Verified**). `--defaults-file` reads only the
       given file. Trade-off: it also skips `/etc/my.cnf` and
       `/etc/my.cnf.d/*`, so a non-default `socket=` there is lost. If that
       matters, read it with `my_print_defaults client client-server
       client-mariadb | grep '^--socket='` and add `socket=` to the generated
       file (consider-level; the compiled-in default socket matches the EL
       and Debian packages).
  2. **Operator-managed option file (new, opt-in):** `MARIADB_DUMP_OPTION_FILE=/etc/ozo-mariadb-backup.cnf`.
     If set, use it as `--defaults-file` and ignore `MARIADB_DUMP_USER/PASS`.
     The script should refuse it (err, exit 1) unless owner is root and mode
     has no group/other bits (`stat -c '%U %a'`). Format:

     ```ini
     [client]
     user="mysql-backup"
     password="the password, with \\ and \" escaped"
     ```
  3. **Unix socket as root (new, opt-in):** `MARIADB_DUMP_AUTH="socket"`. No
     stored secret. Generate a file containing only `[client]` and
     `user=root` and pass it as `--defaults-file`, so a stray `/root/.my.cnf`
     can't change the user. Works out of the box on EL10's MariaDB 10.11:
     `root@localhost` is `... OR unix_socket` (**Verified**); MariaDB 10.4+
     creates it that way (**Documented**). Requires the script to run as OS
     user root, which the cron file does.
  - Validation (`:62`) must then require `MARIADB_DUMP_USER`/`PASS` only in
    mode 1.
  - **My recommendation on the default for new installs:** socket mode. The
    script already runs as OS root, which can read `/var/lib/mysql` directly,
    so DB-root over the socket doesn't widen who can read the data, and it
    removes the only secret. What it gives up is least privilege inside the
    server (a script bug could write). That's a change to the documented
    setup, so it's the human's call; the code change itself is opt-in and
    backwards-compatible.
- **Backwards-compatible:** yes. Mode 1 uses the existing variables unchanged.

### M5. Login failures are reported as "No databases found" (warning)

- **Where:** `ozo-mariadb-backup.sh:106-108`, `:144-147`.
- **What:** the exit status of the `mysql -Bse 'show databases'` call is never
  checked; a bad password gives an empty list and a `warning`. Combined with
  line 193's `> /dev/null 2>&1`, the actual error text (`ERROR 1045 ...`) is
  lost. **Verified** (error text and exit 1 from the client).
- **Fix:** run the listing as its own checked step, and add a privilege
  preflight in the same connection:

  ```bash
  if ! DATABASES="$("${CLIENT_BIN}" "${CRED_ARGS[@]}" -N -B -r -e \
        'SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME' 2>"${ERRFILE}")"
  then  # log ERRFILE at err; return 1
  fi
  while IFS= read -r DATABASE; do ...; done <<< "${DATABASES}"
  ```

  - `-N -B -r`: no header, tab output, raw (no `\t`/`\n` escaping of names).
  - `while read` instead of `for DATABASE in ${DATABASES}` (line 111), so a
    database name with a space isn't split.
  - Preflight (warn or fail, see M1):

    ```sql
    SELECT COUNT(DISTINCT PRIVILEGE_TYPE)
    FROM information_schema.USER_PRIVILEGES
    WHERE PRIVILEGE_TYPE IN ('SELECT', 'SHOW VIEW', 'TRIGGER', 'EVENT');
    ```

    Expect 4. It only sees global privileges, which is what the README
    grants. **Inferred**: not run in the probe; add it to the integration test.
- **Backwards-compatible:** yes (logging and exit code only).

### M6. No restore procedure and no restore test

- Covered in full below ("Restore procedure" and "Restore test design").

## Should fix

### S1. The complete dump command

Replace line 122 with (in this order):

```bash
DUMP_OPTS=(
    --single-transaction          # consistent InnoDB snapshot, no table locks
    --routines --triggers --events
    --default-character-set=utf8mb4
    --no-tablespaces              # MariaDB doesn't use I_S.FILES tablespaces for InnoDB; avoids MySQL 8's PROCESS requirement
    --ignore-table=mysql.event
)
"${DUMP_BIN}" "${CRED_ARGS[@]}" "${DUMP_OPTS[@]}" "${DATABASE}"
```

- Dropped: `--skip-lock-tables` (redundant: `--single-transaction` turns
  `--lock-tables` off; **Documented**), `--routines=TRUE` (same as
  `--routines`), `--flush-logs` (S2).
- Binary choice: use `mariadb-dump`/`mariadb` when present, else
  `mysqldump`/`mysql`. MariaDB 11.0+ deprecates the `mysql*` names
  (**Documented**); 10.11 still has both (**Verified**). Line 73's
  `which mysql mysqldump` check must accept either. Backwards-compatible.

### S2. `--flush-logs` once per database: costly and achieves nothing

- **Where:** `ozo-mariadb-backup.sh:122`.
- **What:** each run rotates the binary log once per database, and it issues
  `FLUSH LOCAL TABLES` (**Verified**: the error message names it). A
  `FLUSH TABLES` waits for every running query on open tables and makes new
  queries queue behind it, so a long report at 04:00 stalls the server.
  Without `--master-data` the dump doesn't record the binlog position, so the
  rotation doesn't make point-in-time recovery possible either.
- **Fix:** remove it; then `RELOAD` drops out of the GRANT. If the human wants
  PITR later, see C2.
- **Backwards-compatible:** dumps are the same; binlogs no longer rotate at
  04:00. Visible only to someone relying on that rotation. Flag to the human
  as a behaviour change, per D2.

### S3. Retention pattern matches other databases' dumps

- **Where:** `ozo-mariadb-backup.sh:130`, `-name "*-${DATABASE}-mysqldump*"`.
- **What:** for database `foo`, `*-foo-mysqldump*` also matches
  `20261201-040000-bar-foo-mysqldump.sql.bz2`. If `bar-foo` has been failing,
  each successful `foo` run deletes `bar-foo`'s last good dumps. Glob
  characters in a database name (`*`, `?`, `[`) widen it further. **Inferred**
  from `find` semantics; easy to show in a Bats unit test.
- **Fix:** anchor on the timestamp and the extension, and escape globs:

  ```bash
  TS='[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]'
  DB_GLOB="$(printf '%s' "${DATABASE}" | sed 's/[][*?\\]/\\&/g')"
  find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f \
       -name "${TS}-${DB_GLOB}-mysqldump.sql.bz2" \
       -mtime +"${MARIADB_DUMP_KEEP_DAYS}" -delete
  ```

  Optionally also never delete the newest successful dump. Backwards-compatible.

### S4. Exact-match skip list, and `sys`

- **Where:** `:114` (`grep -q`, substring), `ozo-mariadb-backup.conf:4`.
- **What:** substring match skips `info` or `schema` (Linny has this too). And
  MariaDB 10.6+ has a `sys` schema of views over `performance_schema`, owned by
  `mariadb.sys`; restoring it onto a server that already has its own is
  pointless at best. **Inferred**; not probed.
- **Fix:** `[[ " ${MARIADB_DUMP_SKIP_DB} " == *" ${DATABASE} "* ]]`. Ship
  `MARIADB_DUMP_SKIP_DB="information_schema performance_schema sys"` in the new
  default config (existing configs keep theirs; with `%config(noreplace)` the
  operator's file wins). Backwards-compatible.

### S5. Non-transactional tables aren't consistent, and nobody is told

- **What:** `--single-transaction` gives a consistent snapshot of InnoDB only;
  MyISAM, Aria and MEMORY tables can change during the dump (**Documented**),
  and with `--single-transaction` they aren't locked at all. The `mysql`
  system database is Aria since 10.4 (**Documented**), but changes there at
  04:00 are rare.
- **Fix:** before each database, list them and log a `warning` naming them:

  ```sql
  SELECT TABLE_NAME, ENGINE
  FROM information_schema.TABLES
  WHERE TABLE_SCHEMA = ? AND TABLE_TYPE = 'BASE TABLE'
    AND ENGINE NOT IN ('InnoDB')
  ORDER BY TABLE_NAME;
  ```

  (Skip the warning for `mysql`.) Pass the name with `mariadb -e` built from
  a quoted literal: escape `\` and `'` in the name, as for the option file.
  Optional per-database fallback: if any are found, dump that database with
  `--lock-tables` instead of `--single-transaction` (needs `LOCK TABLES`,
  already in the README's grant). Warning only: backwards-compatible.
  Fallback: changes locking behaviour, so opt-in.

### S6. The `mysql` system database dump doesn't restore across versions

- **What:** since 10.4, accounts live in `mysql.global_priv` and
  `mysql.user` is a view. A dump of `mysql` restores on the same version; on
  another version it's at best a `mariadb-upgrade` job, at worst broken.
- **Fix:** keep dumping `mysql` (compatibility), and add one extra file per
  run: `mariadb-dump --system=users,plugins,udfs,servers,timezones`
  to `${STAMP}-system-mariadb-dump.sql.bz2` (logical `CREATE USER`/`GRANT`,
  portable). `--system=users` alone works (**Verified**); the other values are
  **Documented** only. It must go through the same success check (M3), and the
  retention pattern must cover it. Opt-in or always-on: always-on is
  backwards-compatible (one more file), but needs a file name that can't
  collide with a database called `system`; suggest the `-mariadb-dump`
  suffix above, which no per-database file uses.

### S7. Exact GRANT (and what each privilege is for)

For the dump command in S1, on MariaDB 10.5 to 11.2:

```sql
CREATE USER IF NOT EXISTS 'mysql-backup'@'localhost'
    IDENTIFIED BY 'the-password';
GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, LOCK TABLES
    ON *.* TO 'mysql-backup'@'localhost';
```

| Privilege | Needed for | Status |
|---|---|---|
| `SELECT` | table data; `mysql.proc` for `--routines` (KB: "requires SELECT on mysql.proc"); `mysql.*` for `--system` | Verified |
| `SHOW VIEW` | views | Verified |
| `TRIGGER` | triggers (else silently omitted) | Verified |
| `EVENT` | `--events` | Verified |
| `LOCK TABLES` | only for the S5 fallback without `--single-transaction` | Verified (error 1044 without it) |
| `RELOAD` | only while `--flush-logs` stays (S2), or with `--master-data` (C2) | Verified |
| `BINLOG MONITOR` | only with `--master-data`/`--gtid` (C2) | Documented |

- Use `CREATE USER` + `GRANT` instead of `GRANT ... IDENTIFIED BY`
  (README line 15): the combined form is gone from MySQL 8 and the split form
  works on both. Drop `flush privileges` (line 16): `GRANT` takes effect
  immediately.
- 11.3+ added a `SHOW CREATE ROUTINE` privilege; global `SELECT` should
  still cover `mysql.proc`, but **not verified** on 11.x. Run the restore test
  on Debian 13 (11.8) once to settle it.
- Optional hardening: `ALTER USER 'mysql-backup'@'localhost' WITH MAX_USER_CONNECTIONS 2;`.

## Consider

- **C1. Cross-database consistency.** Each database is its own snapshot at a
  different moment. Apps whose data spans databases get a set that never
  existed together. Say so in the README; one `--all-databases` file would fix
  it at the cost of per-database restores.
- **C2. Point-in-time recovery.** If wanted: only when `SELECT @@log_bin` is
  1, add `--master-data=2 --gtid` (needs `RELOAD`, `BINLOG MONITOR`). It
  fails hard with binary logging off (error 1381, **Verified**), so it must be
  conditional. With `--single-transaction` it takes a brief global read lock
  per database (**Documented**). Opt-in only.
- **C3. `CREATE DATABASE` isn't in the dump.** Per-database dumps carry no
  database default character set or collation (**Verified**), and the EL10
  server default is `latin1` (**Verified**). Tables keep their own charset,
  but new tables in a restored database would default to latin1. Either
  document creating the database explicitly (done in the restore procedure
  below) or add `--databases` (adds `CREATE DATABASE`/`USE`, which makes
  restoring under a scratch name harder; I'd keep today's shape).
- **C4. Long snapshots on busy servers.** `--single-transaction` holds a read
  view for the whole database dump, so InnoDB purge falls behind (history
  list grows) and any `ALTER TABLE` queues behind the dump's metadata locks,
  with application queries queued behind the `ALTER`. Fine for small
  servers; another reason for C5 on big ones.
- **C5. When `mariadb-backup` (physical, hot) is the better tool.**
  - Logical dump (this script) is right when: data is small enough to restore
    in an acceptable time (rule of thumb: up to a few tens of GB; logical
    restores rebuild every index and run single-threaded); you need to restore
    one database or one table; or the restore target is a different MariaDB
    or MySQL version (dumps are portable, physical backups are not).
  - `mariadb-backup` is right when: data is large or the recovery time
    objective is short (restore is a file copy plus `--prepare`); there are
    many MyISAM/Aria tables (it uses `BACKUP STAGE` to make them consistent,
    which dumps can't; **Documented** for 10.11.8+); or you want incremental
    backups. Needs `GRANT RELOAD, PROCESS, LOCK TABLES, BINLOG MONITOR ON *.*`
    (**Documented**), whole-instance restore by default, and the same major
    version of `mariadb-backup` to prepare.
  - Suggestion: keep dumps as the default; a later minor version could add an
    opt-in `MARIADB_BACKUP_MODE="physical"`. Not for this cycle.
- **C6. Compression.** `zstd` is much faster than `bzip2` at a similar ratio.
  Changes the file extension and needs a new dependency; leave for later,
  opt-in.
- **C7. Socket path under `--defaults-file`.** See M4 mode 1 note.

## Restore procedure (for the README, via Commela)

Written for an operator at a shell on the database server as root.

1. Find the dump and check it's whole:

   ```bash
   ls -l /var/lib/mysql-dump/*-<db>-mysqldump.sql.bz2
   bzip2 -dc FILE | tail -n 1        # must print: -- Dump completed on ...
   ```

2. Restore into a scratch database first. Give it the character set and
   collation of the original (look in a `CREATE TABLE` in the dump if unsure):

   ```bash
   mariadb -e 'CREATE DATABASE `<db>_restore` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci'
   bzip2 -dc FILE | mariadb <db>_restore
   ```

   Run as root (socket). Views, routines and triggers keep their original
   `DEFINER`; creating them for another user needs `SET USER` (root has it),
   and if that user no longer exists they're created but fail when used
   (error 1449).
3. Check it: row counts on key tables, `SHOW TRIGGERS`, `SHOW PROCEDURE
   STATUS WHERE Db = '<db>_restore'`, `SHOW EVENTS`.
   `mariadb-dump` writes view definitions without the database name, so views
   restored under a scratch name point at the scratch tables (**Verified**).
4. To replace the live database (stop the application first):

   ```bash
   mariadb -e 'DROP DATABASE `<db>`; CREATE DATABASE `<db>` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci'
   bzip2 -dc FILE | mariadb <db>
   ```

   This isn't atomic: DDL commits implicitly, so a restore that fails half way
   leaves a half-filled database. If it fails, drop it and run step 4 again.
   Restore any database that this one's views reference first.
5. The `mysql` database: don't load a dump of it into a different MariaDB
   version. Use the `--system` file (S6) instead, or run `mariadb-upgrade`
   after loading on the same major version.
6. Copy dumps off the host: until then they share the server's fate.

## Restore test design (Bats integration, real server)

For Linny to write and Contesta to audit. Runs only when asked (for example
`bats tests/integration`), as root on `ozo-lab-alma10`, with `mariadb-server`
installed. Never against a server with real data: `setup_file` refuses to run
unless `/etc/ozo-lab-test-host` (or a similar marker Linny chooses) exists.

Needs the testability change from plan 4.1: `MARIADB_DUMP_CONFIGURATION`
overridable from the environment.

### Layout

```
tests/integration/
  restore.bats
  fixtures/source.sql        # builds the test databases
  helpers/fingerprint.sh     # prints a stable text fingerprint of one database
```

### `fixtures/source.sql`

```sql
SET NAMES utf8mb4;
DROP DATABASE IF EXISTS ozo_it_main;
DROP DATABASE IF EXISTS info;
DROP DATABASE IF EXISTS `ozo-it-hyphen`;
DROP DATABASE IF EXISTS `x-ozo-it-hyphen`;
DROP DATABASE IF EXISTS ozo_it_broken;

CREATE DATABASE ozo_it_main CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE ozo_it_main;

CREATE TABLE customer (
    customer_id  INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    name         VARCHAR(100)  NOT NULL,
    balance      DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    created_at   DATETIME(6)   NOT NULL,
    note         TEXT          NULL,
    raw_bytes    VARBINARY(16) NULL,
    PRIMARY KEY (customer_id)
) ENGINE=InnoDB;

CREATE TABLE audit_log (
    audit_id     INT UNSIGNED NOT NULL AUTO_INCREMENT,
    customer_id  INT UNSIGNED NOT NULL,
    action       VARCHAR(20)  NOT NULL,
    PRIMARY KEY (audit_id),
    CONSTRAINT fk_audit_customer FOREIGN KEY (customer_id)
        REFERENCES customer (customer_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE legacy_counter (
    counter_id INT NOT NULL PRIMARY KEY,
    hits       INT NOT NULL
) ENGINE=Aria;

CREATE TABLE big (
    big_id INT UNSIGNED NOT NULL PRIMARY KEY,
    digest CHAR(64)     NOT NULL
) ENGINE=InnoDB;

CREATE TRIGGER customer_ai AFTER INSERT ON customer FOR EACH ROW
    INSERT INTO audit_log (customer_id, action) VALUES (NEW.customer_id, 'insert');

INSERT INTO customer (name, balance, created_at, note, raw_bytes) VALUES
    (CONCAT('Bison ', CHAR(0xF09FA6AC USING utf8mb4)), 12.34, '2026-12-06 04:00:00.123456', NULL, 0x00275C0A0D1AFF),
    ('Zoë', -0.01, '2026-01-01 00:00:00.000001', '', NULL),
    ('日本', 9999999999.99, '2026-06-30 23:59:59.999999', 'line1\nline2\ttab', X''),
    (CONCAT('ext-B ', CHAR(0xF0A09C8E USING utf8mb4)), 0.00, '2026-02-28 12:00:00', 'O''Brien \\ back', NULL);

INSERT INTO legacy_counter VALUES (1, 10), (2, 20);
INSERT INTO big (big_id, digest) SELECT seq, SHA2(seq, 256) FROM seq_1_to_50000;

CREATE VIEW v_customer_balance AS
    SELECT customer_id, name, balance FROM customer WHERE balance <> 0;

DELIMITER //
CREATE PROCEDURE p_add_customer(IN p_name VARCHAR(100))
    MODIFIES SQL DATA
BEGIN
    INSERT INTO customer (name, created_at) VALUES (p_name, NOW(6));
END//
CREATE FUNCTION f_total_balance() RETURNS DECIMAL(14,2)
    READS SQL DATA
BEGIN
    RETURN (SELECT COALESCE(SUM(balance), 0) FROM customer);
END//
DELIMITER ;

CREATE EVENT e_nightly_noop ON SCHEDULE EVERY 1 DAY DISABLE
    DO DELETE FROM audit_log WHERE 1 = 0;

-- Substring trap for the skip list (MARIADB_DUMP_SKIP_DB has information_schema)
CREATE DATABASE info CHARACTER SET utf8mb4;
CREATE TABLE info.thing (thing_id INT PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO info.thing VALUES (1);

-- Retention-pattern trap: the pattern "*-ozo-it-hyphen-mysqldump*" (today's line 130)
-- also matches "20261201-040000-x-ozo-it-hyphen-mysqldump.sql.bz2"
CREATE DATABASE `ozo-it-hyphen` CHARACTER SET utf8mb4;
CREATE TABLE `ozo-it-hyphen`.t (t_id INT PRIMARY KEY) ENGINE=InnoDB;
CREATE DATABASE `x-ozo-it-hyphen` CHARACTER SET utf8mb4;
CREATE TABLE `x-ozo-it-hyphen`.t (t_id INT PRIMARY KEY) ENGINE=InnoDB;

-- Deterministic mid-dump failure: a valid table, then an invalid view
CREATE DATABASE ozo_it_broken;
CREATE TABLE ozo_it_broken.a_ok (a_id INT PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO ozo_it_broken.a_ok VALUES (1);
CREATE TABLE ozo_it_broken.gone (gone_id INT) ENGINE=InnoDB;
CREATE VIEW ozo_it_broken.z_bad AS SELECT gone_id FROM ozo_it_broken.gone;
DROP TABLE ozo_it_broken.gone;
```

Load it with `mariadb --default-character-set=utf8mb4 < fixtures/source.sql`
so the fixture's own connection is utf8mb4. Routines and triggers record the
client character set they were created with (`CHARACTER_SET_CLIENT`; the
probe's, created through a utf8mb3 client, recorded `utf8mb3`, **Verified**),
and the dump preserves it, so the fingerprints still match either way.

### `helpers/fingerprint.sh DB`

Prints one stable, sorted text block; tests `diff` two of them. As root over
the socket, `mariadb -N -B -r`:

1. Tables and row counts and checksums, for each
   `SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'DB' AND TABLE_TYPE = 'BASE TABLE' ORDER BY TABLE_NAME`:
   - `SELECT COUNT(*) FROM \`DB\`.\`T\``
   - `CHECKSUM TABLE \`DB\`.\`T\` EXTENDED` (print only the checksum column;
     the first column contains the database name). `EXTENDED` reads every row,
     so it's valid for InnoDB and Aria alike. Checksums are only comparable on
     the same server version, which is the case here (**Verified**: equal
     after restore for InnoDB and Aria).
   - `SHOW CREATE TABLE` (keeps `AUTO_INCREMENT=`, which the dump preserves).
2. Routines:
   `SELECT ROUTINE_TYPE, ROUTINE_NAME, DTD_IDENTIFIER, ROUTINE_DEFINITION, IS_DETERMINISTIC, SQL_DATA_ACCESS, SECURITY_TYPE, SQL_MODE, DEFINER, CHARACTER_SET_CLIENT, COLLATION_CONNECTION FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = 'DB' ORDER BY ROUTINE_TYPE, ROUTINE_NAME`
   plus `information_schema.PARAMETERS` for the same schema ordered by
   `SPECIFIC_NAME, ORDINAL_POSITION`. Exclude `CREATED`/`LAST_ALTERED`.
3. Triggers:
   `SELECT TRIGGER_NAME, EVENT_MANIPULATION, EVENT_OBJECT_TABLE, ACTION_ORDER, ACTION_TIMING, ACTION_STATEMENT, SQL_MODE, DEFINER FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'DB' ORDER BY TRIGGER_NAME`.
4. Views:
   `SELECT TABLE_NAME, VIEW_DEFINITION, CHECK_OPTION, SECURITY_TYPE, DEFINER FROM information_schema.VIEWS WHERE TABLE_SCHEMA = 'DB' ORDER BY TABLE_NAME`.
   `VIEW_DEFINITION` contains the database name (**Verified**), so the helper
   replaces `` `DB`. `` with `` `@DB@`. `` before printing; that lets a
   scratch-name restore compare too.
5. Events:
   `SELECT EVENT_NAME, EVENT_DEFINITION, EVENT_TYPE, INTERVAL_VALUE, INTERVAL_FIELD, STATUS, ON_COMPLETION, SQL_MODE, DEFINER FROM information_schema.EVENTS WHERE EVENT_SCHEMA = 'DB' ORDER BY EVENT_NAME`.
6. Foreign keys:
   `SELECT CONSTRAINT_NAME, TABLE_NAME, REFERENCED_TABLE_NAME, UPDATE_RULE, DELETE_RULE FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE CONSTRAINT_SCHEMA = 'DB' ORDER BY CONSTRAINT_NAME`.

### `restore.bats`

`setup_file`: check marker file; `systemctl start mariadb`; load the
fixture; create the backup account with S7's GRANT and a password containing
`space $ " ' \ # ;` (the escaping matters, **Verified** recipe in M4); write
a test config (mode 0600) pointing `MARIADB_DUMP_DIR` at a fresh
`mktemp -d`, `MARIADB_DUMP_KEEP_DAYS=3`; drop `ozo_it_broken` from the set
used by the happy-path tests (or create it only in its own test); save
fingerprints of every fixture database to `$BATS_FILE_TMPDIR/before/`.
`teardown_file`: drop the fixture databases and the account; remove the dump
dir; restore any `/root/.my.cnf` moved aside.

Tests (each names the finding it guards; those marked "fails today" must fail
on 1.0.2):

1. **Run succeeds and writes one complete file per database.** Exit 0; for
   each non-skipped database exactly one
   `^[0-9]{8}-[0-9]{6}-<db>-mysqldump\.sql\.bz2$`; `bzip2 -dc | tail -n 1`
   matches `^-- Dump completed`; no `*.partial`, no `*.sql` left. (M3)
2. **`info` is dumped.** (S4, fails today)
3. **Files and directory are private.** Dump files 0600, directory 0700.
   (Linny/PaulBlart's finding; fails today)
4. **Round trip, same name.** For each database: `DROP DATABASE`,
   `CREATE DATABASE ... CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci`,
   `bzip2 -dc FILE | mariadb DB`, then `diff` the fingerprint with
   `before/`. Must be empty. (M1, M2; fails today on triggers, events and
   the checksum of `customer`)
5. **Explicit 4-byte check**, for a readable failure:
   `SELECT HEX(name) FROM ozo_it_main.customer WHERE customer_id = 1` equals
   `4269736F6E20F09FA6AC`, and `HEX(raw_bytes)` for the same row equals
   `00275C0A0D1AFF`. (M2; fails today)
6. **Trigger and event present after restore**, by name, in
   `information_schema`. Separate from 4 so the failure says what's missing.
   (M1; fails today)
7. **Scratch-name restore** (the documented procedure): restore
   `ozo_it_main`'s dump into `ozo_it_main_restore`, fingerprint with the
   `@DB@` substitution, diff with `before/ozo_it_main`. Empty.
8. **Mid-dump failure.** Create `ozo_it_broken`; run: exit 1; no
   `*-ozo_it_broken-mysqldump.sql.bz2` and no partial file; the other
   databases still have complete files; journal has an `err` line naming
   `ozo_it_broken`
   (`journalctl -t "OZO MariaDB Backup" --since "@$START" -p err`). (M3; fails
   today: exit 0 and a 1.4 KB `.sql` remains)
9. **Failed dump doesn't trigger retention.** Before test 8's run, place an
   old file `20000101-000000-ozo_it_broken-mysqldump.sql.bz2` with
   `touch -d '10 days ago'`; it must still exist afterwards.
10. **Retention only touches its own database.** Place old files for
    `ozo-it-hyphen` and `x-ozo-it-hyphen`; make `x-ozo-it-hyphen`'s dump fail by
    adding an invalid view to it (as in `ozo_it_broken`); run; the old
    `x-ozo-it-hyphen` file must survive the successful `ozo-it-hyphen` run. (S3; fails today)
11. **Wrong password.** Config with a bad `MARIADB_DUMP_PASS`: exit 1, `err`
    in the journal containing `1045`, no new files, old files untouched. (M5;
    fails today: warning "No databases found")
12. **Missing privilege is reported.** Account with the README's old grant
    (`SELECT, RELOAD, LOCK TABLES, SHOW VIEW`): run reports the missing
    `TRIGGER`/`EVENT` (M1 preflight; behaviour per the human's decision).
13. **Password never on a command line.** While a run is in progress, sample
    `/proc/[0-9]*/cmdline` every 50 ms; the password must never appear.
    Best-effort (timing); the Bats unit tests with stubs are the reliable
    check. (M4; fails today)
14. **`/root/.my.cnf` can't hijack the account.** Move any existing
    `/root/.my.cnf` aside (restore it in teardown), write one containing
    `[client]` and `user=nonexistent`, run: exit 0 and complete files. Fails
    with `--defaults-extra-file` (the user is overridden, **Verified**), passes
    with `--defaults-file`. (M4)
15. **Socket mode** (if implemented): `MARIADB_DUMP_AUTH="socket"`, no
    user or password: exit 0 and complete files. (M4)
16. **Disk full** (optional): `MARIADB_DUMP_DIR` on a 64 KiB tmpfs
    (`mount -t tmpfs -o size=64k`); exit 1, no final file for `big`, no
    partial left, earlier good files kept. (M3)

Engine coverage: run once on `ozo-lab-alma10` (10.11). Run once on
`ozo-lab-debian13` (MariaDB 11.8) to settle the 11.x privilege question in S7
and the `mysqldump` deprecation warning, even though Debian packaging is
still pending. EL9's 10.5 needs a VM the lab doesn't have yet.

## Sources

- MariaDB KB, "Configuring MariaDB with Option Files": read order (extra file
  before `~/.my.cnf`), "must be given as the first argument", groups,
  quoting and escapes. https://mariadb.com/kb/en/configuring-mariadb-with-option-files/
- MariaDB KB, "mariadb-dump": `--single-transaction` (InnoDB only, turns off
  `--lock-tables`), `--flush-logs` per database and `RELOAD`, `--routines`
  needs `SELECT` on `mysql.proc`, `--system` values, default character set
  utf8mb4, `--force`, the "Dump completed" trailer, `--master-data`/`--gtid`,
  `mysqldump` name deprecated from 11.0. https://mariadb.com/kb/en/mariadb-dump/
- MariaDB KB, "SHOW TRIGGERS": "This statement requires the TRIGGER
  privilege." https://mariadb.com/kb/en/show-triggers/
- MariaDB KB, "mariadb-backup Overview": backup-user GRANT, `BACKUP STAGE`
  from 10.11.8, incremental support. https://mariadb.com/kb/en/mariabackup-overview/
- Probes on `ozo-lab-alma10`, MariaDB 10.11.19, 2026-12-06 (this review).
