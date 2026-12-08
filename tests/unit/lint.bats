#!/usr/bin/env bats
# Static checks: shellcheck, and the version number agreeing everywhere it lives.
# Run: bats tests/unit

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert
    ROOT="${BATS_TEST_DIRNAME}/../.."
}

@test "shellcheck passes on the script, the build script and the test helpers" {
    # A missing shellcheck fails the test rather than skipping it (REVIEW-2026-12-06-TESTS.md finding 7)
    if ! command -v shellcheck > /dev/null
    then
        fail "shellcheck is not installed; it is required for the unit tests (see the README, Testing)"
    fi
    run shellcheck -x -s bash "${ROOT}/ozo-mariadb-backup.sh" "${ROOT}/ozo-rpmbuild.sh" \
        "${BATS_TEST_DIRNAME}/helpers.bash" "${ROOT}/tests/integration/helpers/fingerprint.sh" \
        "${ROOT}/tests/integration/restore.bats" "${ROOT}/tests/package/rpm-lifecycle.sh" \
        "${ROOT}/tests/package/build-old-rpm.sh" "${ROOT}/tests/integration/cross-version.sh"
    assert_success
}

@test "the version agrees in the script, the spec, the build script and the change logs" {
    local version
    version="$(sed -n 's/^Version: *//p' "${ROOT}/ozo-mariadb-backup.spec")"
    [ -n "${version}" ]
    # Whole-line and fixed-string matches, so the dots in the version are not wildcards
    run grep -cxF "# Version    : ${version}" "${ROOT}/ozo-mariadb-backup.sh"
    assert_output "1"
    run grep -cxF "VERSION=\"${version}\"" "${ROOT}/ozo-rpmbuild.sh"
    assert_output "1"
    run grep -cF "|${version}|" "${ROOT}/CHANGELOG.md"
    assert_output "1"
    run grep -c -- "- ${version//./[.]}-1$" "${ROOT}/ozo-mariadb-backup.spec"
    assert_output "1"
}

@test "the shipped configuration file is valid Bash and sets every setting" {
    run bash -n "${ROOT}/ozo-mariadb-backup.conf"
    assert_success
    # Socket authentication is the default for new installations (D6): no user or password is set
    run bash -c 'set -u; source "$1"; printf "%s|" "$MARIADB_DUMP_AUTH" "${MARIADB_DUMP_USER-unset}" "${MARIADB_DUMP_PASS-unset}" "$MARIADB_DUMP_DIR" "$MARIADB_DUMP_SKIP_DB" "$MARIADB_DUMP_KEEP_DAYS"' _ "${ROOT}/ozo-mariadb-backup.conf"
    assert_success
    assert_output 'socket|unset|unset|/var/lib/mysql-dump|information_schema performance_schema sys|3|'
}

@test "the cron file still runs the script daily at 04:00 as root" {
    run grep -E '^00 04 +\* +\* +\* +root /usr/sbin/ozo-mariadb-backup.sh$' "${ROOT}/ozo-mariadb-backup"
    assert_success
}
