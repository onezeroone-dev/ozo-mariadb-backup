#!/bin/sh
# The remote command lines expand on this side on purpose:
# shellcheck disable=SC2029
# cross-version.sh SOURCE_HOST TARGET_HOST [REMOTE_REPO]: dump the restore
# fixture on one MariaDB server and restore it on another (integration test
# 17, DeBrA's design). Run from a workstation with SSH access as root to both
# disposable test hosts, after syncing this repo to REMOTE_REPO on each
# (default /root/work/ozo-mariadb-backup). For example, MariaDB 10.11 to 11.8:
#   sh tests/integration/cross-version.sh ozo-lab-alma10 ozo-lab-debian13
# On SOURCE_HOST it runs integration test 1 with OZO_IT_EXPORT_DUMPS set, so
# the main run's dumps are kept; it copies them through this machine to
# TARGET_HOST and runs test 17 there with OZO_IT_FOREIGN_DUMPS set. Both runs
# clean up their test databases and accounts; the dump copies are removed.
# Exit status: 0 if both runs pass, 1 otherwise.
set -eu

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]
then
    echo "usage: $0 SOURCE_HOST TARGET_HOST [REMOTE_REPO]" >&2
    exit 1
fi
src="$1"
dst="$2"
repo="${3:-/root/work/ozo-mariadb-backup}"
remote_dir=/root/work/ozo-mariadb-backup-xv
local_dir="$(mktemp -d)"
trap 'rm -rf -- "${local_dir}"' EXIT

status=0
# The remote paths are fixed strings without spaces or quotes, so they are
# safe in the remote command lines below.
ssh "${src}" "rm -rf ${remote_dir} && cd '${repo}' && OZO_MARIADB_BACKUP_INTEGRATION=1 OZO_IT_EXPORT_DUMPS=${remote_dir} bats -f '^1 ' tests/integration" || status=1
if [ "${status}" -eq 0 ]
then
    scp -q "${src}:${remote_dir}/*" "${local_dir}/"
    ssh "${dst}" "rm -rf ${remote_dir} && mkdir -p ${remote_dir}"
    scp -q "${local_dir}"/* "${dst}:${remote_dir}/"
    ssh "${dst}" "cd '${repo}' && OZO_MARIADB_BACKUP_INTEGRATION=1 OZO_IT_FOREIGN_DUMPS=${remote_dir} bats -f '^17 ' tests/integration" || status=1
fi
ssh "${src}" "rm -rf ${remote_dir}" || true
ssh "${dst}" "rm -rf ${remote_dir}" || true
exit "${status}"
