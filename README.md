# OZO MariaDB Backup Installation and Configuration

## Overview
This script creates a dump of all MariaDB databases and performs history maintenance. It runs with no arguments. When executed, it iterates through the MariaDB databases and creates a compressed dump file in `MARIADB_DUMP_DIR` (typically `/var/lib/mysql-dump`). Upon successfully dumping a database, it will delete any dump files older than `MARIADB_DUMP_KEEP_DAYS` days. This script should work with MySQL, too.

A dump counts as successful only when `mariadb-dump` exits 0, the compression succeeds and the dump ends with the `-- Dump completed` line; otherwise the partial file is removed and the run exits 1. Dump files are readable by root only. The script logs to the system log with facility `local0` and the tag `OZO MariaDB Backup`; because the tag contains spaces, find its messages with `journalctl SYSLOG_FACILITY=16` (not `journalctl -t`).

## Prerequisites
Install MariaDB, start services, and create a `mysql-backup` database user (substituting a strong password for '****************'.)

### AlmaLinux, Red Hat Enterprise Linux, Rocky Linux
```
dnf -y install mariadb mariadb-server
systemctl enable --now mariadb
mariadb
MariaDB> CREATE USER 'mysql-backup'@'localhost' IDENTIFIED BY '****************';
MariaDB> GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD ON *.* TO 'mysql-backup'@'localhost';
MariaDB> quit;
```
Run `mariadb` as root: current MariaDB lets the operating system's root user in as database user `root` over the Unix socket, without a password. `TRIGGER` and `EVENT` are needed for triggers and events to be included in the dumps, and `RELOAD` for `--flush-logs`.

**Upgrading from 1.0.x:** the grant in earlier versions of this README lacked `TRIGGER` and `EVENT`, so triggers and events were left out of every dump. Run once:
```
GRANT TRIGGER, EVENT ON *.* TO 'mysql-backup'@'localhost';
```
Until you do, the script logs a warning naming the missing privileges and keeps dumping as before.

### Debian
PENDING.

## Installation
To install this script on your system, you must first register the One Zero One repository.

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

### Debian (DEB)
PENDING.

### Upgrading from 1.0.x
Your existing `/etc/ozo-mariadb-backup.conf`, cron schedule, dump directory and dump file names keep working. Version 1.1.0 fixes security problems: earlier versions installed the configuration file (with the database password) readable by every local user, passed the password on the command line, and wrote dumps readable by every local user. After upgrading:

1. Check `/etc/ozo-mariadb-backup.conf` still holds your settings and is mode 0600 (`stat -c %a /etc/ozo-mariadb-backup.conf`). The package keeps your edited file and makes it 0600; the new default arrives as `/etc/ozo-mariadb-backup.conf.rpmnew`, which you can compare and delete.
2. Change the backup account's password (`ALTER USER 'mysql-backup'@'localhost' IDENTIFIED BY '...';`) and put the new one in the configuration file, because the old one may have been read.
3. Grant `TRIGGER` and `EVENT` (see Prerequisites).

See [CHANGELOG.md](CHANGELOG.md) for everything that changed.

## Configuration
### Modify /etc/ozo-mariadb-backup.conf
Set `MARIADB_DUMP_PASS` with the password you create for `mysql-backup` in the prerequisite steps, above. Review the remaining variables and adjust as needed to suit your environment. The file is read by Bash as root; keep it owned by root and mode 0600. The script refuses to read it if another user owns it or can write to it.

|Variable|Example Value|Description|
|--------|-------------|-----------|
|MARIADB_DUMP_USER|`"mysql-backup"`|The user that was granted permission to dump all databases.|
|MARIADB_DUMP_PASS|`"****************"`|The password for the `MARIADB_DUMP_USER` user.|
|MARIADB_DUMP_DIR|`"/var/lib/mysql-dump"`|The output directory for compressed dump files. The script will attempt to create this directory (mode 0700) if it does not already exist.|
|MARIADB_DUMP_SKIP_DB|`"information_schema performance_schema sys"`|A space-separated list of databases to skip. Each entry must be a whole database name.|
|MARIADB_DUMP_KEEP_DAYS|`3`|Age in days after which a database's dump files are deleted (a whole number), each time that database is dumped successfully. This number can be low if backups are routinely performed of the system running MariaDB.|
|MARIADB_DUMP_AUTH|`"socket"`|Optional (1.1.0 and later). `"password"` (the default) uses `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`. `"socket"` connects as database user `root` over the Unix socket with no stored password; the user and password settings are then ignored.|
|MARIADB_DUMP_OPTION_FILE|`"/etc/ozo-mariadb-backup.cnf"`|Optional (1.1.0 and later). A MariaDB option file you manage, with `user=` and `password=` in a `[client]` section, used instead of `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`. It must be owned by root and mode 0600.|

### Configure Cron
Modify `/etc/cron.d/ozo-mariadb-backup` to suit your scheduling needs. The default configuration runs `ozo-mariadb-backup.sh` every day at 4:00am.

## Testing
The unit tests need Bats (with the bats-support and bats-assert libraries) and ShellCheck, but no database:
```bash
bats tests/unit
```
The integration and restore tests need root and a disposable MariaDB server; they create and drop test databases and accounts, and run only when asked:
```bash
OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration
```
The package test installs, upgrades and removes the RPM on a disposable Enterprise Linux machine:
```bash
bash tests/package/rpm-lifecycle.sh OLD.rpm NEW.rpm
```

## Notes
Please visit [One Zero One](https://onezeroone.dev) to learn more about my other work.
