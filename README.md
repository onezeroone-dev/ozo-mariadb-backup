# OZO MariaDB Backup Installation and Configuration

## Overview
OZO MariaDB Backup makes a nightly logical dump of each MariaDB database with `mariadb-dump` (or `mysqldump`), and deletes old dumps. A logical dump is a file of SQL statements that recreates the database. This is not MariaDB's own `mariadb-backup` tool (formerly Mariabackup), which makes physical copies of the data files; see [Choosing a backup method](#choosing-a-backup-method).

The script runs with no arguments, usually from cron. Each run lists the databases on the local server and writes one compressed dump file per database to `MARIADB_DUMP_DIR` (typically `/var/lib/mysql-dump`). After each database is dumped successfully, the script deletes that database's dump files older than `MARIADB_DUMP_KEEP_DAYS` days. It should work with MySQL too.

A dump counts as successful only when `mariadb-dump` exits 0, the compression succeeds and the dump ends with the `-- Dump completed` line; otherwise the partial file is removed and the run exits 1. Dump files are readable by `root` only.

It's written for system administrators who run MariaDB on Enterprise Linux.

## Prerequisites
Install MariaDB, start it, and create a `mysql-backup` database user, replacing `'****************'` with a strong password.

### AlmaLinux, Red Hat Enterprise Linux, Rocky Linux
```bash
dnf -y install mariadb mariadb-server
systemctl enable --now mariadb
mariadb
```

At the `MariaDB>` prompt:

```sql
CREATE USER 'mysql-backup'@'localhost' IDENTIFIED BY '****************';
GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD ON *.* TO 'mysql-backup'@'localhost';
quit;
```

Run `mariadb` as `root`: current MariaDB lets the operating system's `root` user in as database user `root` over the Unix socket, without a password. The backup account needs `SELECT` and `SHOW VIEW` for tables and views, `TRIGGER` and `EVENT` for triggers and events to be included in the dumps, and `RELOAD` for `--flush-logs`.

**Upgrading from 1.0.x:** the grant in earlier versions of this README lacked `TRIGGER` and `EVENT`, so triggers and events were left out of every dump. Run this once:

```sql
GRANT TRIGGER, EVENT ON *.* TO 'mysql-backup'@'localhost';
```

Until you do, the script logs a warning naming the missing privileges and keeps dumping as before.

### Debian
There's no Debian package yet.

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
Your existing `/etc/ozo-mariadb-backup.conf`, cron schedule, dump directory and dump file names keep working. Version 1.1.0 fixes security problems: earlier versions installed the configuration file (with the database password) readable by every local user, passed the password on the command line, and wrote dumps readable by every local user. After upgrading:

1. Check that `/etc/ozo-mariadb-backup.conf` still holds your settings and is mode 0600 (`stat -c %a /etc/ozo-mariadb-backup.conf`). The package keeps your edited file and makes it 0600; the new default arrives as `/etc/ozo-mariadb-backup.conf.rpmnew`, which you can compare and delete.
2. Change the backup account's password (`ALTER USER 'mysql-backup'@'localhost' IDENTIFIED BY '...';`) and put the new one in the configuration file, because the old one may have been read.
3. Grant `TRIGGER` and `EVENT` (see [Prerequisites](#prerequisites)).

See the [change log](CHANGELOG.md) for everything that changed.

## Configuration
### Modify /etc/ozo-mariadb-backup.conf
Set `MARIADB_DUMP_PASS` to the password you created for `mysql-backup` in the prerequisite steps above. Review the remaining variables and adjust them to suit your environment. The file is run by Bash as `root`, so keep it owned by `root` and mode 0600. The script refuses to read it if another user owns it or can write to it.

|Variable|Example value|Description|
|--------|-------------|-----------|
|MARIADB_DUMP_USER|`"mysql-backup"`|The database user that was granted permission to dump all databases.|
|MARIADB_DUMP_PASS|`"****************"`|The password for `MARIADB_DUMP_USER`.|
|MARIADB_DUMP_DIR|`"/var/lib/mysql-dump"`|The directory for the compressed dump files. The script creates it (mode 0700) if it doesn't exist.|
|MARIADB_DUMP_SKIP_DB|`"information_schema performance_schema sys"`|A space-separated list of databases to skip. Each entry must be a whole database name.|
|MARIADB_DUMP_KEEP_DAYS|`3`|Age in days (a whole number) after which a database's dump files are deleted, each time that database is dumped successfully. This number can be low if the server running MariaDB is itself backed up routinely.|
|MARIADB_DUMP_AUTH|`"socket"`|Optional (1.1.0 and later). `"password"` (the default) uses `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`. `"socket"` connects as database user `root` over the Unix socket with no stored password; the user and password settings are then ignored.|
|MARIADB_DUMP_OPTION_FILE|`"/etc/ozo-mariadb-backup.cnf"`|Optional (1.1.0 and later). A MariaDB option file you manage, with `user=` and `password=` in a `[client]` section, used instead of `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`. It must be owned by `root` and mode 0600.|

Each dump file is named `YYYYmmdd-HHMMSS-<database>-mysqldump.sql.bz2`, for example `/var/lib/mysql-dump/20261206-040001-shop-mysqldump.sql.bz2`.

### Configure cron
Modify `/etc/cron.d/ozo-mariadb-backup` to suit your scheduling needs. The default configuration runs `ozo-mariadb-backup.sh` every day at 4:00am.

## Usage
```bash
/usr/sbin/ozo-mariadb-backup.sh
```

The script takes no arguments; cron runs it as described in [Configure cron](#configure-cron). It must run as `root`.

The exit status is 0 when every database is dumped and 1 on any failure.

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

With the variable set, the tests fail if they aren't run as `root`, instead of skipping, so a run that tested nothing can't pass.

Test 17 (cross-version restore) restores dumps made on another MariaDB server version, and is skipped in a normal run. To run it, copy the repository to `/root/work/ozo-mariadb-backup` on two disposable test servers with different MariaDB versions. Then run this from a machine that can reach both as `root` over SSH; `SOURCE_HOST` makes the dumps and `TARGET_HOST` restores them:

```bash
sh tests/integration/cross-version.sh SOURCE_HOST TARGET_HOST
```

The package test installs, upgrades and removes the RPM, as `root`, on a disposable Enterprise Linux machine where `ozo-mariadb-backup` isn't installed:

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
This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Linny (Linux code review, fixes and tests), DeBrA (database review and restore-test design), PaulBlart (security review), Lawra (licensing review), Commela (comments and documentation) and Contesta (test audit). The consultant and the agents are all Claude, run with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
