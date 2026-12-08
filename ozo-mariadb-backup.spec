Name:      ozo-mariadb-backup
Version:   2.0.1
Release:   1%{?dist}
Summary:   Creates a dump of all MariaDB databases and performs history maintenance
BuildArch: noarch

License:   GPL-2.0-only
URL:       https://github.com/onezeroone-dev/ozo-mariadb-backup
Source0:   %{name}-%{version}.tar.gz

Requires:  bash
Requires:  bzip2
Requires:  coreutils
Requires:  crontabs
Requires:  cronie
Requires:  findutils
Requires:  grep
Requires:  systemd
Requires:  util-linux
Requires:  /usr/bin/flock
Requires:  (%{_bindir}/mariadb or %{_bindir}/mysql)
Requires:  (%{_bindir}/mariadb-dump or %{_bindir}/mysqldump)

%description
Creates a bzip2-compressed dump of each MariaDB (or MySQL) database on the
local server every night, checks each dump is complete, and deletes dumps
older than a set number of days.

%prep
%setup -q

%build
# Nothing to build: a shell script, its configuration and a cron file.

%install
install -D -p -m 0600 ozo-mariadb-backup.conf %{buildroot}%{_sysconfdir}/ozo-mariadb-backup.conf
install -D -p -m 0644 ozo-mariadb-backup %{buildroot}%{_sysconfdir}/cron.d/ozo-mariadb-backup
install -D -p -m 0755 ozo-mariadb-backup.sh %{buildroot}%{_sbindir}/ozo-mariadb-backup.sh

%post
# The configuration holds the database password. Versions before 2.0.0
# installed it world-readable, and rpm keeps an edited file's old mode on
# upgrade, so make it private here.
if [ -f %{_sysconfdir}/ozo-mariadb-backup.conf ]; then
    chmod 0600 %{_sysconfdir}/ozo-mariadb-backup.conf || :
fi

%files
# Set default attributes so the doc and licence directories are 0755; a default ACL on the build tree would otherwise make them 0775
%defattr(-,root,root,0755)
%license LICENSE
%doc README.md CHANGELOG.md
%attr(0600,root,root) %config(noreplace) %{_sysconfdir}/ozo-mariadb-backup.conf
%attr(0644,root,root) %config(noreplace) %{_sysconfdir}/cron.d/ozo-mariadb-backup
%attr(0755,root,root) %{_sbindir}/ozo-mariadb-backup.sh

%changelog
* Mon Dec 07 2026 One Zero One RPM Manager <repositories@onezeroone.dev> - 2.0.1-1
- Package: set the documentation and licence directories to mode 0755, even
  when the build tree has a default ACL (rpmlint non-standard-dir-perm).
* Mon Dec 07 2026 One Zero One RPM Manager <repositories@onezeroone.dev> - 2.0.0-1
- Security: configuration installed 0600 and kept on upgrade (%%config(noreplace))
- Security: password passed in a private option file, not on the command line
- Security: dump files 0600 and a new dump directory 0700
- A failed or incomplete dump now fails the run and leaves no partial file
- Dumps use utf8mb4 and include triggers, and events when the account has EVENT
- Exact matching for MARIADB_DUMP_SKIP_DB and for retention
- New setting MARIADB_DUMP_AUTH: socket authentication is the default for new
  installs; configurations that set a user or password keep password authentication
- New settings MARIADB_DUMP_SOCKET_USER and MARIADB_DUMP_OPTION_FILE
- An existing dump directory others can open is made 0700 (unless it holds other files)
- A lock (flock) stops overlapping runs; a second run exits 1
- System log tag is now ozo-mariadb-backup (journalctl -t finds it)
* Sat Aug 01 2026 One Zero One RPM Manager <repositories@onezeroone.dev> - 1.0.2-1
- Minor bugfix
* Sun Aug 03 2025 One Zero One RPM Manager <repositories@onezeroone.dev> - 1.0.1-1
- Minor docstring update
* Fri Mar 17 2023 One Zero One RPM Manager <repositories@onezeroone.dev> - 1.0.0-1
- Initial release
