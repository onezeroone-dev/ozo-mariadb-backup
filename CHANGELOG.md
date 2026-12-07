# OZO MariaDB Backup Change Log

|Date|Version|Comment|
|----|-------|-------|
|2026-Dec-06|1.1.0|Security and reliability release; see "Version 1.1.0" below.|
|2026-Aug-01|1.0.2|Minor bugfix.|
|2025-Aug-03|1.0.1|Minor docstring update.|
|2023-Mar-17|1.0.0|Initial release.|

## Version 1.1.0

Existing configurations (`MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`), the
cron schedule, the dump directory and the dump file names keep working.

**Security fixes.** In 1.0.x, any local user on the database server could read
the backup account's password (in the configuration file and on the command
line) and the dump files, which hold every database and every database
account's password hash. Everyone running 1.0.x should upgrade, then:

- change the backup account's password;
- if people you don't fully trust have accounts on the server, also change the
  passwords of the database accounts in the dumps;
- check the permissions of any copies of old dumps kept elsewhere, because the
  upgrade only changes files in the dump directory.

The changes:

- `/etc/ozo-mariadb-backup.conf` is installed mode 0600 and marked
  `%config(noreplace)`. Earlier versions installed it world-readable, and an
  RPM upgrade replaced an edited file with the placeholder. The package makes
  an existing file 0600 on upgrade; the script logs a warning if the file is
  readable by other users and refuses to read it if others can write to it or
  it isn't owned by root.
- **Behaviour change:** the system log tag is now `ozo-mariadb-backup`, so
  `journalctl -t ozo-mariadb-backup` finds the messages. The old tag,
  `OZO MariaDB Backup`, contained spaces, which `journalctl -t` can't match;
  change any monitoring that searches for it.
- The password is written to a private temporary option file and passed with
  `--defaults-file`, instead of on the `mysql`/`mysqldump` command line, where
  any local user could see it.
- Dump files are created mode 0600 and a new dump directory 0700. Existing dump
  files are made 0600 on the first run; an existing directory that others can
  open is reported, not changed. If another user or service read the dumps
  directly, it can't any more.

**Fixes:**

- A failed or incomplete dump (no `-- Dump completed` trailer, or a compression
  error) now fails the run (exit 1), logs the client's error at `err`, and
  leaves no partial file. Before, a failed dump could leave a partial `.sql`
  file and the run could still exit 0.
- A login failure is logged at `err` with the server's error, instead of
  "No databases found". The final "Finished ... with errors" message is logged
  at `err`.
- Dumps use `utf8mb4`. The old `utf8` (3-byte) setting turned 4-byte characters
  such as emoji into `?`.
- Triggers are dumped explicitly, and events are dumped when the account has
  the `EVENT` privilege. **Existing installations:** the 1.0.x README's grant
  lacks `TRIGGER` and `EVENT`, so triggers and events were silently left out of
  every dump. Run once:
  `GRANT TRIGGER, EVENT ON *.* TO 'mysql-backup'@'localhost';`
  Until then the script logs a warning naming the missing privileges and keeps
  dumping as before.
- `MARIADB_DUMP_SKIP_DB` matches whole names. Before, any database whose name
  was part of an entry (for example `info` or `schema`) was skipped silently;
  such databases are now dumped, which may use more disk space. Database names
  with spaces are dumped as one database.
- Retention deletes only the dumps of the database just dumped. Before, a
  successful dump of `foo` also deleted old dumps of `x-foo`.
- `MARIADB_DUMP_KEEP_DAYS` must be a whole number; if it isn't, the dumps still
  run, nothing is deleted, and the run exits 1.
- `--flush-logs` stays, so binary logs still rotate at backup time.

**New (opt-in):**

- `MARIADB_DUMP_AUTH="socket"`: connect as database user `root` over the Unix
  socket, with no stored password.
- `MARIADB_DUMP_OPTION_FILE`: use an option file you manage (owned by root,
  mode 0600) instead of `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`.
- A warning names tables that aren't InnoDB, which `--single-transaction`
  can't keep consistent.
- `mariadb` and `mariadb-dump` are used when present (the `mysql` names are
  deprecated from MariaDB 11.0), otherwise `mysql` and `mysqldump`. The
  service check accepts `mariadb`, `mysqld` or `mysql`.
- The shipped configuration skips the `sys` schema too (existing
  configurations keep their own list).
