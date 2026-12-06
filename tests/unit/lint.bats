#!/usr/bin/env bats
# Static checks: shellcheck, and the version number agreeing everywhere it lives.
# Run: bats tests/unit

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert
    ROOT="${BATS_TEST_DIRNAME}/../.."
}

@test "shellcheck passes on the script, the build script and the test helpers" {
    if ! command -v shellcheck > /dev/null
    then
        skip "shellcheck is not installed"
    fi
    run shellcheck -x -s bash "${ROOT}/ozo-mariadb-backup.sh" "${ROOT}/ozo-rpmbuild.sh" \
        "${BATS_TEST_DIRNAME}/helpers.bash" "${ROOT}/tests/integration/helpers/fingerprint.sh" \
        "${ROOT}/tests/integration/restore.bats" "${ROOT}/tests/package/rpm-lifecycle.sh"
    assert_success
}

@test "the version agrees in the script, the spec, the build script and the change logs" {
    local version
    version="$(sed -n 's/^Version: *//p' "${ROOT}/ozo-mariadb-backup.spec")"
    [ -n "${version}" ]
    run grep -c "^# Version    : ${version}$" "${ROOT}/ozo-mariadb-backup.sh"
    assert_output "1"
    run grep -c "^VERSION=\"${version}\"$" "${ROOT}/ozo-rpmbuild.sh"
    assert_output "1"
    run grep -c "|${version}|" "${ROOT}/CHANGELOG.md"
    assert_output "1"
    run grep -c -- "- ${version}-1$" "${ROOT}/ozo-mariadb-backup.spec"
    assert_output "1"
}

@test "the shipped configuration file is valid Bash and sets every setting" {
    run bash -n "${ROOT}/ozo-mariadb-backup.conf"
    assert_success
    run bash -c 'set -u; source "$1"; printf "%s|" "$MARIADB_DUMP_USER" "$MARIADB_DUMP_PASS" "$MARIADB_DUMP_DIR" "$MARIADB_DUMP_SKIP_DB" "$MARIADB_DUMP_KEEP_DAYS"' _ "${ROOT}/ozo-mariadb-backup.conf"
    assert_success
    assert_output 'mysql-backup|****************|/var/lib/mysql-dump|information_schema performance_schema sys|3|'
}

@test "the cron file still runs the script daily at 04:00 as root" {
    run grep -E '^00 04 +\* +\* +\* +root /usr/sbin/ozo-mariadb-backup.sh$' "${ROOT}/ozo-mariadb-backup"
    assert_success
}
