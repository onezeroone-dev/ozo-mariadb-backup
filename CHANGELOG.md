# OZO MariaDB Backup Change Log

|Date|Version|Comment|
|----|-------|-------|
|2026-Dec-07|2.0.1|Package only: the documentation and licence directories (`/usr/share/doc/ozo-mariadb-backup`, `/usr/share/licenses/ozo-mariadb-backup`) are now always mode 0755. A 2.0.0 RPM built where the build tree had a default ACL (access control list) gave them mode 0775 instead. The script's behaviour and its configuration are unchanged.|
|2026-Dec-07|2.0.0|Security and reliability release; see "Version 2.0.0" below.|
|2026-Aug-01|1.0.2|Minor bugfix.|
|2025-Aug-03|1.0.1|Minor docstring update.|
|2023-Mar-17|1.0.0|Initial release.|

## Version 2.0.0

Version 2.0.0 marks a large reworking of the script and its package rather
than a break with 1.0.x.

Existing configurations (`MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`), the
cron schedule, the dump directory and the dump file names keep working. An
existing configuration keeps password authentication; new installations use
socket authentication.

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
  files are made 0600 on the first run. **Behaviour change:** an existing dump
  directory that others can open is changed to 0700, with a warning in the log
  saying so, unless it holds files other than dumps or has the sticky bit (it
  may then be shared, so it's left alone with a warning). If another user or
  service read the dumps directly, it can't any more.
- **Socket authentication is the default for new installations.** The shipped
  configuration sets `MARIADB_DUMP_AUTH="socket"`: the script connects over
  the Unix socket as database user `root` (or `MARIADB_DUMP_SOCKET_USER`) and
  no password is stored anywhere. A configuration without `MARIADB_DUMP_AUTH`
  uses password authentication if it sets `MARIADB_DUMP_USER` or
  `MARIADB_DUMP_PASS` (every 1.0.x configuration does), and socket
  authentication otherwise. See the README, "How the script logs in".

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
- **Behaviour change:** only one run at a time. Each run holds a lock on
  `/run/lock/ozo-mariadb-backup.lock` (`flock`); a run that starts while another
  is still going logs an error, dumps nothing and exits 1. Before, two runs
  could dump the same databases at once and race over retention.

**New (opt-in):**

- `MARIADB_DUMP_AUTH` (`"password"` or `"socket"`) chooses the
  authentication explicitly. In socket mode the script always connects over
  the socket, even if the system's client settings name a host or TCP.
- `MARIADB_DUMP_SOCKET_USER` (default `root`) names a least-privilege socket
  account, on MariaDB 11.6 and later (`IDENTIFIED VIA unix_socket AS 'root'`)
  or MySQL (`auth_socket`).
- `MARIADB_DUMP_OPTION_FILE`: use an option file you manage (owned by root,
  mode 0600) instead of `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`.
- A warning names tables that aren't InnoDB, which `--single-transaction`
  can't keep consistent.
- `mariadb` and `mariadb-dump` are used when present (the `mysql` names are
  deprecated from MariaDB 11.0), otherwise `mysql` and `mysqldump`. The
  service check accepts `mariadb`, `mysqld` or `mysql`.
- The shipped configuration skips the `sys` schema too (existing
  configurations keep their own list).
