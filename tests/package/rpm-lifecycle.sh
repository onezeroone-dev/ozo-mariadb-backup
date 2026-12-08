#!/bin/bash
# rpm-lifecycle.sh OLD_RPM NEW_RPM: install, upgrade and remove test for the
# package (PaulBlart MB-2). Run only when asked, as root, on a disposable
# Enterprise Linux test VM where ozo-mariadb-backup isn't installed:
#   bash tests/package/rpm-lifecycle.sh ozo-mariadb-backup-1.0.2-1.el10.noarch.rpm ozo-mariadb-backup-2.0.1-1.el10.noarch.rpm
# run-package-test.sh builds both RPMs (NEW_RPM in a build tree with a
# group-writable default ACL) and runs this in EL10 and EL9 containers.
# Checks:
#   1. upgrade with an edited config: the edit is kept, the mode becomes 0600,
#      the new default arrives as .rpmnew;
#   2. upgrade with an unedited config: the new default is installed, 0600;
#   3. removal saves an edited config as .rpmsave (still 0600) and removes
#      the cron file;
#   4. a fresh install has a 0600 config, verifies cleanly, and removes cleanly.
# After the upgrade and the fresh install it also checks that the doc and
# licence directories are 0755 root:root (2.0.0 packaged them 0775 when built
# in a tree with a default ACL).
# Exit status: 0 if every check passes, 1 otherwise. Leaves the package removed.
set -euo pipefail

if [[ $# -ne 2 || "${EUID}" -ne 0 ]]
then
    echo "usage (as root): $0 OLD_RPM NEW_RPM" >&2
    exit 1
fi
old="$(readlink -f "$1")"
new="$(readlink -f "$2")"
conf=/etc/ozo-mariadb-backup.conf
fails=0

check() {
    # check DESCRIPTION COMMAND...: run COMMAND, print PASS or FAIL.
    local description="$1"
    shift
    if "$@"
    then
        echo "PASS: ${description}"
    else
        echo "FAIL: ${description}"
        fails=$((fails + 1))
    fi
}

mode_is() { [[ "$(stat -c %a "$1")" == "$2" ]]; }
mode_owner_is() { [[ "$(stat -c '%a:%U:%G' "$1")" == "$2" ]]; }
docdir=/usr/share/doc/ozo-mariadb-backup
licensedir=/usr/share/licenses/ozo-mariadb-backup

clean() {
    dnf -q -y remove ozo-mariadb-backup > /dev/null 2>&1 || true
    rm -f "${conf}" "${conf}.rpmnew" "${conf}.rpmsave"
}
trap clean EXIT

if rpm -q ozo-mariadb-backup > /dev/null 2>&1
then
    echo "ozo-mariadb-backup is already installed; refusing to touch it." >&2
    exit 1
fi
clean

echo "## 1. upgrade with an edited config"
dnf -q -y install "${old}" > /dev/null
check "1.0.x installs the config 0644 (the bug being fixed)" mode_is "${conf}" 644
sed -i 's/^MARIADB_DUMP_PASS=.*/MARIADB_DUMP_PASS="edited-secret"/' "${conf}"
dnf -q -y upgrade "${new}" > /dev/null
check "the edited password is kept" grep -qx 'MARIADB_DUMP_PASS="edited-secret"' "${conf}"
check "the kept config is now 0600" mode_is "${conf}" 600
check "the new default config arrives as .rpmnew" test -f "${conf}.rpmnew"
check "the .rpmnew is 0600" mode_is "${conf}.rpmnew" 600
check "the script is 0755" mode_is /usr/sbin/ozo-mariadb-backup.sh 755
check "the cron file is unchanged" grep -qx '00 04  \*  \*  \*  root /usr/sbin/ozo-mariadb-backup.sh' /etc/cron.d/ozo-mariadb-backup
check "the licence is installed" test -f /usr/share/licenses/ozo-mariadb-backup/LICENSE
check "the documentation directory is 0755 root:root" mode_owner_is "${docdir}" 755:root:root
check "the licence directory is 0755 root:root" mode_owner_is "${licensedir}" 755:root:root

echo "## 3. removal with an edited config"
dnf -q -y remove ozo-mariadb-backup > /dev/null
check "the edited config is saved as .rpmsave" grep -qx 'MARIADB_DUMP_PASS="edited-secret"' "${conf}.rpmsave"
check "the .rpmsave is 0600" mode_is "${conf}.rpmsave" 600
check "the cron file is removed" test ! -e /etc/cron.d/ozo-mariadb-backup
check "the script is removed" test ! -e /usr/sbin/ozo-mariadb-backup.sh
clean

echo "## 2. upgrade with an unedited config"
dnf -q -y install "${old}" > /dev/null
dnf -q -y upgrade "${new}" > /dev/null
check "the new default config is installed" grep -qx 'MARIADB_DUMP_SKIP_DB="information_schema performance_schema sys"' "${conf}"
check "it is 0600" mode_is "${conf}" 600
check "no .rpmnew is left" test ! -e "${conf}.rpmnew"
clean

echo "## 4. fresh install and removal"
dnf -q -y install "${new}" > /dev/null
check "the config is 0600" mode_is "${conf}" 600
check "rpm -V reports nothing" test -z "$(rpm -V ozo-mariadb-backup)"
check "the documentation directory is 0755 root:root" mode_owner_is "${docdir}" 755:root:root
check "the licence directory is 0755 root:root" mode_owner_is "${licensedir}" 755:root:root
dnf -q -y remove ozo-mariadb-backup > /dev/null
check "the config is removed" test ! -e "${conf}"
check "nothing of the package is left in /etc/cron.d" test ! -e /etc/cron.d/ozo-mariadb-backup

echo "failures: ${fails}"
[[ "${fails}" -eq 0 ]]
