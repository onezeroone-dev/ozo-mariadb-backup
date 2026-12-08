# OZO MariaDB Backup Installation and Configuration

## Overview
OZO MariaDB Backup makes a nightly logical dump of each MariaDB database with `mariadb-dump` (or `mysqldump`), and deletes old dumps. A logical dump is a file of SQL statements that recreates the database. This is not MariaDB's own `mariadb-backup` tool (formerly Mariabackup), which makes physical copies of the data files; see [Choosing a backup method](#choosing-a-backup-method).

The script runs with no arguments, usually from cron. Each run lists the databases on the local server and writes one compressed dump file per database to `MARIADB_DUMP_DIR` (typically `/var/lib/mysql-dump`). After each database is dumped successfully, the script deletes that database's dump files older than `MARIADB_DUMP_KEEP_DAYS` days. It should work with MySQL too.

A dump counts as successful only when `mariadb-dump` exits 0, the compression succeeds and the dump ends with the `-- Dump completed` line; otherwise the partial file is removed and the run exits 1. Dump files are readable by `root` only.

It's written for system administrators who run MariaDB on Enterprise Linux.

## Prerequisites
Install MariaDB and start it:

### AlmaLinux, Red Hat Enterprise Linux, Rocky Linux
```bash
dnf -y install mariadb mariadb-server
systemctl enable --now mariadb
```

### Debian
There's no Debian package yet.

### How the script logs in
Choose how the script logs in to the database. New installations use socket authentication (option 1), which needs no further setup on MariaDB 10.4 and later and stores no password.

#### Option 1: socket authentication as database user root (the default)
The script runs as the operating system's `root` user and connects over the Unix socket as database user `root`, with no password. MariaDB 10.4 and later create `root@localhost` so that this works, and Enterprise Linux 9 (MariaDB 10.5) and 10 (MariaDB 10.11) ship such versions. Check it with:

```bash
mariadb -e "SHOW CREATE USER 'root'@'localhost'"
```

The output must mention `unix_socket`. The shipped configuration already sets `MARIADB_DUMP_AUTH="socket"`, so there's nothing else to do.

Database user `root` can do anything in the server, not only read. It doesn't let anyone read more than before, because the operating system's `root` user can already read MariaDB's data files, but a least-privilege account (options 2 and 3) limits what a mistake could change.

#### Option 2: a least-privilege socket account (MariaDB 11.6 and later, or MySQL)
From MariaDB 11.6, a socket account can name the operating system user allowed to use it, so `root` can log in as a backup account that can only read. As `root`, run `mariadb`, then at the `MariaDB>` prompt:

```sql
CREATE USER 'ozo-mariadb-backup'@'localhost' IDENTIFIED VIA unix_socket AS 'root';
GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD ON *.* TO 'ozo-mariadb-backup'@'localhost';
quit;
```

Then set `MARIADB_DUMP_SOCKET_USER="ozo-mariadb-backup"` in the configuration.

This option doesn't work before MariaDB 11.6, which includes the 10.5 and 10.11 that Enterprise Linux ships. Those versions ignore the `AS` name and let the operating system user log in only as the database user of the same name, so the login fails with error 1698. Use option 1 or 3 there.

On MySQL, the plugin is called `auth_socket` and must be loaded first. The `AS` name works the same way, but this hasn't been tested with the script:

```sql
INSTALL PLUGIN auth_socket SONAME 'auth_socket.so';
CREATE USER 'ozo-mariadb-backup'@'localhost' IDENTIFIED WITH auth_socket AS 'root';
GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD ON *.* TO 'ozo-mariadb-backup'@'localhost';
```

On Enterprise Linux, MySQL's `root@localhost` uses a password, so option 1 doesn't work with MySQL there unless you change that account.

#### Option 3: password authentication
This is how versions 1.0.x worked, and existing configurations keep it. Create a `mysql-backup` database user, replacing `'****************'` with a strong password. As `root`, run `mariadb`, then:

```sql
CREATE USER 'mysql-backup'@'localhost' IDENTIFIED BY '****************';
GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD ON *.* TO 'mysql-backup'@'localhost';
quit;
```

In the configuration, set `MARIADB_DUMP_AUTH="password"` (or remove that line) and set `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`. To keep the password out of the configuration file, use `MARIADB_DUMP_OPTION_FILE` instead (see [Configuration](#configuration)).

#### Privileges
The backup account needs `SELECT` and `SHOW VIEW` for tables and views, `TRIGGER` and `EVENT` for triggers and events to be included in the dumps, and `RELOAD` for `--flush-logs`. Database user `root` has them all.

**Upgrading from 1.0.x:** the grant in earlier versions of this README lacked `TRIGGER` and `EVENT`, so triggers and events were left out of every dump. Run this once:

```sql
GRANT TRIGGER, EVENT ON *.* TO 'mysql-backup'@'localhost';
```

Until you do, the script logs a warning naming the missing privileges and keeps dumping as before.

## Installation
To install this script on your system, first register the One Zero One repository.

### AlmaLinux 10, Red Hat Enterprise Linux 10, Rocky Linux 10 (RPM)
```bash
rpm -Uvh https://repositories.onezeroone.dev/el/10/noarch/onezeroone-release-latest.el10.noarch.rpm
rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-ONEZEROONE
dnf repolist
dnf -y install ozo-mariadb-backup
```

### AlmaLinux 9, Red Hat Enterprise Linux 9, Rocky Linux 9 (RPM)
```bash
rpm -Uvh https://repositories.onezeroone.dev/el/9/noarch/onezeroone-release-latest.el9.noarch.rpm
rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-ONEZEROONE
dnf repolist
dnf -y install ozo-mariadb-backup
```

### Upgrading from 1.0.x
Version 2.0.0 marks a large reworking rather than a break: your existing `/etc/ozo-mariadb-backup.conf`, cron schedule, dump directory and dump file names keep working. It fixes security problems: earlier versions installed the configuration file (with the database password) readable by every local user, passed the password on the command line, and wrote dumps readable by every local user. After upgrading:

1. Check that `/etc/ozo-mariadb-backup.conf` still holds your settings and is mode 0600 (`stat -c %a /etc/ozo-mariadb-backup.conf`). The package keeps your edited file and makes it 0600; the new default arrives as `/etc/ozo-mariadb-backup.conf.rpmnew`, which you can compare and delete.
2. Change the backup account's password (`ALTER USER 'mysql-backup'@'localhost' IDENTIFIED BY '...';`) and put the new one in the configuration file, because the old one may have been read. If you move to socket authentication instead (see below), drop the account rather than changing its password.
3. If you keep password authentication, grant `TRIGGER` and `EVENT` (see [Privileges](#privileges)).

An upgraded configuration that sets `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS` keeps password authentication; you don't need to add `MARIADB_DUMP_AUTH`. If you never edited the 1.0.x configuration, the upgrade replaces it with the new default, which uses socket authentication. (Its password was a placeholder, so those backups never logged in.)

To move an existing installation to socket authentication:

1. Set `MARIADB_DUMP_AUTH="socket"` and delete the `MARIADB_DUMP_PASS` line.
2. Run the script and check that it succeeds.
3. Drop the old account (`DROP USER 'mysql-backup'@'localhost';`).

See the [change log](CHANGELOG.md) for everything that changed.

## Configuration
### Modify /etc/ozo-mariadb-backup.conf
The shipped configuration uses socket authentication (see [How the script logs in](#how-the-script-logs-in)). For password authentication, set the variables listed under option 3 there. Review the remaining variables and adjust them to suit your environment. The file is run by Bash as `root`, so keep it owned by `root` and mode 0600. The script refuses to read it if another user owns it or can write to it.

|Variable|Example value|Description|
|--------|-------------|-----------|
|MARIADB_DUMP_AUTH|`"socket"`|Optional (2.0.0 and later). `"socket"` or `"password"`. The next table shows what happens when it isn't set.|
|MARIADB_DUMP_SOCKET_USER|`"ozo-mariadb-backup"`|Optional (2.0.0 and later). The database user for socket authentication. The default is `root`. Any other account must allow the operating system user `root` (option 2 under [How the script logs in](#how-the-script-logs-in)).|
|MARIADB_DUMP_USER|`"mysql-backup"`|Password authentication only. The database user that was granted permission to dump all databases.|
|MARIADB_DUMP_PASS|`"****************"`|Password authentication only. The password for `MARIADB_DUMP_USER`. With socket authentication it isn't used; if it's still set, the script logs a warning so you can remove it.|
|MARIADB_DUMP_DIR|`"/var/lib/mysql-dump"`|The directory for the compressed dump files. The script creates it (mode 0700) if it doesn't exist. If it exists and other users can open it, the script changes it to mode 0700 and logs a warning saying so; it leaves the directory alone (with a warning) if it holds files other than dumps or has the sticky bit, because then it may be shared.|
|MARIADB_DUMP_SKIP_DB|`"information_schema performance_schema sys"`|A space-separated list of databases to skip. Each entry must be a whole database name.|
|MARIADB_DUMP_KEEP_DAYS|`3`|Age in days (a whole number) after which a database's dump files are deleted, each time that database is dumped successfully. This number can be low if the server running MariaDB is itself backed up routinely.|
|MARIADB_DUMP_OPTION_FILE|`"/etc/ozo-mariadb-backup.cnf"`|Optional (2.0.0 and later). A MariaDB option file you manage, with `user=` and `password=` in a `[client]` section, used instead of `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`. It must be owned by `root` and mode 0600. Leave `MARIADB_DUMP_AUTH` unset (or `"password"`) when you use it.|

The script chooses how to log in from these settings:

|Settings|Authentication|
|--------|--------------|
|`MARIADB_DUMP_OPTION_FILE` is set|The option file. `MARIADB_DUMP_AUTH` must be unset or `"password"`.|
|`MARIADB_DUMP_AUTH="password"`|`MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`; both must be set.|
|`MARIADB_DUMP_AUTH="socket"`|The Unix socket, as `MARIADB_DUMP_SOCKET_USER` (default `root`), with no password. The script always connects over the socket in this mode, even if the system's MariaDB client settings name a host or TCP.|
|`MARIADB_DUMP_AUTH` not set (or empty), and `MARIADB_DUMP_USER` or `MARIADB_DUMP_PASS` set|Password, as in 1.0.x. This keeps every existing configuration working unchanged.|
|`MARIADB_DUMP_AUTH`, `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS` all not set (or empty)|Socket.|
|`MARIADB_DUMP_AUTH` set to anything else|Refused: the run exits 1.|

Each dump file is named `YYYYmmdd-HHMMSS-<database>-mysqldump.sql.bz2`, for example `/var/lib/mysql-dump/20261206-040001-shop-mysqldump.sql.bz2`.

### Configure cron
Modify `/etc/cron.d/ozo-mariadb-backup` to suit your scheduling needs. The default configuration runs `ozo-mariadb-backup.sh` every day at 4:00am.

## Usage
```bash
/usr/sbin/ozo-mariadb-backup.sh
```

The script takes no arguments; cron runs it as described in [Configure cron](#configure-cron). It must run as `root`.

The exit status is 0 when every database is dumped and 1 on any failure.

Only one run happens at a time. Each run holds a lock on `/run/lock/ozo-mariadb-backup.lock` (with `flock`) until it ends. If a run is still going when the next one starts, for example a slow dump when cron starts the next day's run, the new run logs `Another OZO MariaDB Backup run is in progress` at priority `err`, dumps nothing and exits 1.

Messages go to the system log with facility `local0` and the tag `ozo-mariadb-backup`. Find them with `journalctl -t` or select the `local0` facility (number 16):

```bash
journalctl -t ozo-mariadb-backup --since today
journalctl SYSLOG_FACILITY=16 --since today
```

Version 1.0.x used the tag `OZO MariaDB Backup`, which `journalctl -t` can't find because of the spaces; if your monitoring searches for it, change it to `ozo-mariadb-backup`.

## Choosing a backup method
Each database is dumped separately, at a slightly different moment. If an application keeps related data in more than one database, the dumps of those databases may not match each other exactly. Tables that aren't InnoDB (the script logs a warning naming them) may also be inconsistent within their own dump.

A logical dump like this is the right choice when the data is small enough to restore in an acceptable time (as a rule of thumb, up to a few tens of gigabytes, because a restore rebuilds every index), when you want to restore one database or one table, or when you restore to a different MariaDB or MySQL version. MariaDB's own `mariadb-backup` tool is the better choice for large databases, a short restore time, many MyISAM or Aria tables, or incremental backups; it copies the whole server, and its backups restore only to the same major version.

## Restore
Run these steps as `root` on the database server. Replace `<db>` with the database name and `FILE` with the dump file.

1. Find the dump and check that it's complete; the last line must start with `-- Dump completed`:

    ```bash
    ls -l /var/lib/mysql-dump/*-<db>-mysqldump.sql.bz2
    bzip2 -dc FILE | tail -n 1
    ```

2. Restore into a scratch database first. A dump doesn't record the database's character set and collation, so give the new database the ones the original had (a `CREATE TABLE` statement in the dump shows them if you're unsure):

    ```bash
    mariadb -e 'CREATE DATABASE `<db>_restore` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci'
    bzip2 -dc FILE | mariadb <db>_restore
    ```

    Views, routines and triggers keep their original `DEFINER` (the account they run as). Database user `root` may create them for another account; if that account no longer exists, they're created but fail when used (error 1449).
3. Check the restored database: compare row counts on important tables, and run `SHOW TRIGGERS`, `SHOW PROCEDURE STATUS WHERE Db = '<db>_restore'` and `SHOW EVENTS`. Views restored under the scratch name point at the scratch tables.
4. To replace the live database, stop the application that uses it first, then:

    ```bash
    mariadb -e 'DROP DATABASE `<db>`; CREATE DATABASE `<db>` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci'
    bzip2 -dc FILE | mariadb <db>
    ```

    This isn't atomic: a restore that fails half way leaves a half-filled database. If it fails, run this step again. If this database's views refer to another database, restore that one first.
5. Don't load a dump of the `mysql` system database into a different MariaDB version. On the same major version, run `mariadb-upgrade` after loading it.

Dumps on the database server share its fate: if the server's disk fails, they're lost with it. Copy them to another system regularly, for example with a backup tool such as OZO Rdiff Backup (whose default settings include `/var/lib/mysql-dump`), and keep the copies as private as the originals, because they hold every database and the password hashes of every database account.

## Monitoring
Look for errors from the last day:

```bash
journalctl -t ozo-mariadb-backup -p err --since yesterday
```

A run that failed logs `Finished MariaDB Backup with errors.` Your monitoring system can alert on that line, or on the exit status if it runs the script itself. Warnings (`-p warning`) name missing privileges and tables that aren't InnoDB.

## Testing
The unit tests need Bats (with the `bats-support` and `bats-assert` libraries), ShellCheck, `bzip2` and the GNU versions of `stat` and `touch`, but no database. A missing ShellCheck fails the lint test rather than skipping it:

```bash
bats tests/unit
```

The integration and restore tests need `root` and a disposable MariaDB server. They create and drop test databases and accounts, and run only when asked:

```bash
OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration
```

With the variable set, the tests fail if they aren't run as `root`, instead of skipping, so a run that tested nothing can't pass. They also hold the real lock file `/run/lock/ozo-mariadb-backup.lock` for a moment, so don't run them while a real backup could start.

Test 17 (cross-version restore) restores dumps made on another MariaDB server version, and is skipped in a normal run. To run it, copy the repository to `/root/work/ozo-mariadb-backup` on two disposable test servers with different MariaDB versions. Then run this from a machine that can reach both as `root` over SSH; `SOURCE_HOST` makes the dumps and `TARGET_HOST` restores them:

```bash
sh tests/integration/cross-version.sh SOURCE_HOST TARGET_HOST
```

The package test installs, upgrades and removes the RPM. To run it in one step in throwaway AlmaLinux 10 and 9 containers, use `tests/package/run-package-test.sh` on an Enterprise Linux machine with `git`, `rpm-build`, `rpmlint`, `setfacl` (from the `acl` package) and `podman`. It builds the older release (`v1.0.2` by default) and this tree's RPM, both unsigned. It builds this tree's RPM in a scratch tree with a group-writable default ACL (access control list), as the build hosts have, so the test also checks that the documentation and licence directories come out mode 0755. If the machine has no git clone, set `OZO_MB_OLD_SOURCE` to an archive of the older release, made as shown below:

```bash
bash tests/package/run-package-test.sh
OZO_MB_OLD_SOURCE=/path/to/old.tar.gz bash tests/package/run-package-test.sh
```

To run the test itself, as `root`, on a disposable Enterprise Linux machine where `ozo-mariadb-backup` isn't installed:

```bash
bash tests/package/rpm-lifecycle.sh OLD.rpm NEW.rpm
```

`OLD.rpm` is an earlier release, built unsigned from its own commit and spec. In a git clone on an Enterprise Linux machine with `rpm-build`:

```bash
bash tests/package/build-old-rpm.sh v1.0.2 /var/tmp/old-rpm
```

Here `v1.0.2` is the tag of version 1.0.2. If the test machine has no clone, make an archive in a clone elsewhere, copy it to the test machine and pass its path instead of the tag. On Windows, keep `core.autocrlf=false` as shown, or Git gives the archive CRLF line endings and the script refuses it:

```bash
git -c core.autocrlf=false archive --format=tar.gz --prefix=old/ -o old.tar.gz v1.0.2
bash tests/package/build-old-rpm.sh old.tar.gz /var/tmp/old-rpm
```

To build an unsigned test RPM in a scratch tree on an Enterprise Linux machine, without touching `/srv/rpmbuild` or needing the signing key, set two variables that the build hosts leave unset:

```bash
OZO_RPMBUILD_TOPDIR=/var/tmp/rpmbuild-test OZO_RPMBUILD_NOSIGN=1 bash ozo-rpmbuild.sh
```

## Notes
* [Change log](CHANGELOG.md)
* [Security policy](SECURITY.md): how to report a security problem.
* Please visit [One Zero One](https://onezeroone.dev) to learn more about my other work.

## License
Copyright (C) 2023-2026 Andy Lievertz.

This script is free software, released under the [GNU General Public License, version 2](LICENSE) only (SPDX: `GPL-2.0-only`). It comes with no warranty, to the extent permitted by law; see sections 11 and 12 of the licence.

## Trademarks
MariaDB is a registered trademark of MariaDB plc. MySQL is a registered trademark of Oracle and/or its affiliates. Red Hat and Red Hat Enterprise Linux are trademarks or registered trademarks of Red Hat, Inc. or its subsidiaries in the United States and other countries. AlmaLinux is a trademark of the AlmaLinux OS Foundation. Rocky Linux is a trademark of the Rocky Enterprise Software Foundation. Debian is a registered trademark owned by Software in the Public Interest, Inc. Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries. Claude and Claude Code are trademarks of Anthropic. This project isn't affiliated with, sponsored by or endorsed by any of these organisations, including MariaDB plc, the MariaDB Foundation and Oracle; their names are used only to identify the software that the script works with or was built with.

## Acknowledgements
This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Linny (Linux code review, fixes and tests), DeBrA (database review, restore-test design and socket authentication), PaulBlart (security review), Lawra (licensing review), Commela (comments and documentation) and Contesta (test audit). The consultant and the agents are all Claude, run with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
