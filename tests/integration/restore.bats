#!/usr/bin/env bats
# shellcheck disable=SC2016  # SQL backticks in single quotes are intended
# Integration and restore tests against a real MariaDB server (DeBrA's design,
# agents-documentation/REVIEW-2026-12-06-DATABASE.md, "Restore test design").
#
# Run only when asked, as root, on a disposable test host:
#   OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration
# It refuses to run unless the host name starts with "ozo-lab-" or the file
# /etc/ozo-mariadb-backup-test-host exists. Once opted in, it fails (rather
# than skips) when not run as root. It creates and drops the databases
# ozo_it_main, info, ozo-it-hyphen, x-ozo-it-hyphen, ozo_it_broken,
# ozo_it_main_restore, ozo_it_t5, ozo_it_t6 and ozo_it_xv, and the accounts
# ozo_it_backup, ozo_it_oldgrant and ozotest_it_socket; test 15f holds the
# real lock file /run/lock/ozo-mariadb-backup.lock for a moment. Never run it
# on a server with real data.
#
# Cross-version restore (test 17, DeBrA's design): set OZO_IT_EXPORT_DUMPS=DIR
# on the source server to copy the main run's dumps and the fixture's
# fingerprints (DB.fingerprint) to DIR, then OZO_IT_FOREIGN_DUMPS=DIR on the
# target server to restore them there and compare with the source's
# fingerprints. (The target's own fixture isn't the reference: a routine keeps
# the collation_connection it was created with, which is the server default,
# utf8mb4_general_ci on 10.11 and utf8mb4_uca1400_ai_ci on 11.8.)
# tests/integration/cross-version.sh does both from a workstation over SSH.

SCRIPT="${OZO_TEST_SCRIPT:-${BATS_TEST_DIRNAME}/../../ozo-mariadb-backup.sh}"
FINGERPRINT="${BATS_TEST_DIRNAME}/helpers/fingerprint.sh"
FIXTURE="${BATS_TEST_DIRNAME}/fixtures/source.sql"
FIXTURE_DBS=(ozo_it_main info ozo-it-hyphen x-ozo-it-hyphen)
# Exercises the option-file escaping: space $ " ' \ # ;
# (OZO_IT_PASSWORD overrides it, to run 1.0.2, which breaks on such passwords.)
DEFAULT_PASSWORD='p w$"'"'"'\#;x'
PASSWORD="${OZO_IT_PASSWORD:-${DEFAULT_PASSWORD}}"
TAG="ozo-mariadb-backup"

setup_file() {
    if [[ "${OZO_MARIADB_BACKUP_INTEGRATION:-}" != 1 ]]
    then
        skip "integration tests run only with OZO_MARIADB_BACKUP_INTEGRATION=1"
    fi
    # Opted in but not root: a failure, not a skip, so a run that tested nothing can't pass
    if [[ "${EUID}" -ne 0 ]]
    then
        echo "integration tests need root (OZO_MARIADB_BACKUP_INTEGRATION=1 is set)" >&2
        return 1
    fi
    if [[ "$(hostname)" != ozo-lab-* && ! -e /etc/ozo-mariadb-backup-test-host ]]
    then
        skip "not a test host (see the header of this file)"
    fi
    export BATS_NO_PARALLELIZE_WITHIN_FILE=true
    systemctl start mariadb

    mariadb --default-character-set=utf8mb4 < "${FIXTURE}"
    # A login-path-independent way to set a password with quotes in it
    local sqlpass
    sqlpass="${PASSWORD//\\/\\\\}"
    sqlpass="${sqlpass//\'/\\\'}"
    mariadb <<EOF
DROP USER IF EXISTS 'ozo_it_backup'@'localhost', 'ozo_it_oldgrant'@'localhost';
CREATE USER 'ozo_it_backup'@'localhost' IDENTIFIED BY '${sqlpass}';
GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, RELOAD ON *.* TO 'ozo_it_backup'@'localhost';
CREATE USER 'ozo_it_oldgrant'@'localhost' IDENTIFIED BY '${sqlpass}';
GRANT SELECT, RELOAD, LOCK TABLES, SHOW VIEW ON *.* TO 'ozo_it_oldgrant'@'localhost';
EOF

    mkdir -p "${BATS_FILE_TMPDIR}/before"
    local db
    for db in "${FIXTURE_DBS[@]}"
    do
        bash "${FINGERPRINT}" "${db}" > "${BATS_FILE_TMPDIR}/before/${db}"
    done

    # The main run, shared by tests 1 to 7
    export MAIN_DIR="${BATS_FILE_TMPDIR}/main-dumps"
    write_config "${BATS_FILE_TMPDIR}/main.conf" "${MAIN_DIR}"
    local rc=0
    MARIADB_DUMP_CONFIGURATION="${BATS_FILE_TMPDIR}/main.conf" bash "${SCRIPT}" > "${BATS_FILE_TMPDIR}/main.out" 2>&1 || rc=$?
    echo "${rc}" > "${BATS_FILE_TMPDIR}/main.status"

    # Keep the main run's dumps for a cross-version restore on another server
    if [[ -n "${OZO_IT_EXPORT_DUMPS:-}" ]]
    then
        mkdir -p "${OZO_IT_EXPORT_DUMPS}"
        cp -p "${MAIN_DIR}"/*-mysqldump.sql.bz2 "${OZO_IT_EXPORT_DUMPS}/"
        for db in "${FIXTURE_DBS[@]}"
        do
            cp "${BATS_FILE_TMPDIR}/before/${db}" "${OZO_IT_EXPORT_DUMPS}/${db}.fingerprint"
        done
    fi
}

teardown_file() {
    if [[ "${OZO_MARIADB_BACKUP_INTEGRATION:-}" != 1 || "${EUID}" -ne 0 ]]
    then
        return 0
    fi
    mariadb <<'EOF' || true
DROP DATABASE IF EXISTS ozo_it_main;
DROP DATABASE IF EXISTS ozo_it_main_restore;
DROP DATABASE IF EXISTS ozo_it_t5;
DROP DATABASE IF EXISTS ozo_it_t6;
DROP DATABASE IF EXISTS ozo_it_xv;
DROP DATABASE IF EXISTS info;
DROP DATABASE IF EXISTS `ozo-it-hyphen`;
DROP DATABASE IF EXISTS `x-ozo-it-hyphen`;
DROP DATABASE IF EXISTS ozo_it_broken;
DROP USER IF EXISTS 'ozo_it_backup'@'localhost', 'ozo_it_oldgrant'@'localhost', 'ozotest_it_socket'@'localhost';
EOF
    if [[ -e /root/.my.cnf.ozo-it-saved ]]
    then
        mv -f /root/.my.cnf.ozo-it-saved /root/.my.cnf
    fi
}

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert
}

# write_config FILE DUMP_DIR [EXTRA LINES]
write_config() {
    local file="$1" dir="$2"
    shift 2
    {
        echo 'MARIADB_DUMP_USER="ozo_it_backup"'
        printf 'MARIADB_DUMP_PASS=%q\n' "${PASSWORD}"
        printf 'MARIADB_DUMP_DIR=%q\n' "${dir}"
        echo 'MARIADB_DUMP_SKIP_DB="information_schema performance_schema sys ozo_it_broken"'
        echo 'MARIADB_DUMP_KEEP_DAYS=3'
        if [[ $# -gt 0 ]]
        then
            printf '%s\n' "$@"
        fi
    } > "${file}"
    chmod 0600 "${file}"
}

# run_backup CONFIG: run the script as cron would (umask 022), recording the start time.
run_backup() {
    START="$(date +%s)"
    run bash -c 'umask 022; MARIADB_DUMP_CONFIGURATION="$1" exec bash "$2"' _ "$1" "${SCRIPT}"
}

# journal_since PRIORITY: this run's messages at that priority or worse.
# The tag has no spaces, so journalctl -t finds the messages by
# SYSLOG_IDENTIFIER (1.0.x used a tag with spaces, which -t
# could never find).
journal_since() {
    sleep 1
    journalctl -q -o cat --since "@${START}" -p "$1" -t "${TAG}" SYSLOG_FACILITY=16
}

# dump_of DIR DB: the dump files of exactly DB in DIR (not of x-DB).
dump_of() {
    local f re
    re="^[0-9]{8}-[0-9]{6}-$2-mysqldump\.sql\.bz2$"
    for f in "$1"/*-mysqldump.sql.bz2
    do
        if [[ -f "${f}" && "$(basename "${f}")" =~ ${re} ]]
        then
            printf '%s\n' "${f}"
        fi
    done
}

# restore DB FILE [TARGET]: recreate TARGET (default DB) and load FILE into it.
restore() {
    local target="${3:-$1}"
    mariadb -e "DROP DATABASE IF EXISTS \`${target}\`; CREATE DATABASE \`${target}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
    bzip2 -dc "$2" | mariadb "${target}"
}

@test "1 (M3): the run succeeds and writes one complete file per database, nothing partial" {
    run cat "${BATS_FILE_TMPDIR}/main.status"
    assert_output "0"
    run cat "${BATS_FILE_TMPDIR}/main.out"
    assert_output ""
    local db n
    for db in "${FIXTURE_DBS[@]}" mysql
    do
        n="$(dump_of "${MAIN_DIR}" "${db}" | grep -c .)"
        [ "${n}" -eq 1 ]
        run bash -c 'bzip2 -dc "$1" | tail -n 1' _ "$(dump_of "${MAIN_DIR}" "${db}")"
        assert_output --regexp '^-- Dump completed'
    done
    run find "${MAIN_DIR}" -name '*.partial' -o -name '*.sql'
    assert_output ""
    [ -z "$(dump_of "${MAIN_DIR}" ozo_it_broken)" ]
}

@test "2 (S4): the database 'info' is dumped" {
    [ -n "$(dump_of "${MAIN_DIR}" info)" ]
}

@test "3 (MB-1): the dump directory is 0700 and the files 0600" {
    run stat -c %a "${MAIN_DIR}"
    assert_output "700"
    run bash -c 'stat -c %a "$1"/* | sort -u' _ "${MAIN_DIR}"
    assert_output "600"
}

@test "4 (M1, M2): each database restored under its own name matches its fingerprint" {
    local db
    for db in "${FIXTURE_DBS[@]}"
    do
        restore "${db}" "$(dump_of "${MAIN_DIR}" "${db}")"
        run diff "${BATS_FILE_TMPDIR}/before/${db}" <(bash "${FINGERPRINT}" "${db}")
        assert_success
    done
}

# Tests 5 and 6 restore into their own scratch database, so they test a
# restore whatever ran before them (REVIEW-2026-12-06-TESTS.md finding 1).
@test "5 (M2): the 4-byte character and the binary column survive the round trip" {
    restore ozo_it_main "$(dump_of "${MAIN_DIR}" ozo_it_main)" ozo_it_t5
    run mariadb -N -B -e "SELECT HEX(name), HEX(raw_bytes) FROM ozo_it_t5.customer WHERE customer_id = 1"
    assert_output $'4269736F6E20F09FA6AC\t00275C0A0D1AFF'
    mariadb -e 'DROP DATABASE ozo_it_t5'
}

@test "6 (M1): the trigger and the event exist after the restore" {
    restore ozo_it_main "$(dump_of "${MAIN_DIR}" ozo_it_main)" ozo_it_t6
    run mariadb -N -B -e "SELECT TRIGGER_NAME FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'ozo_it_t6'"
    assert_output "customer_ai"
    run mariadb -N -B -e "SELECT EVENT_NAME FROM information_schema.EVENTS WHERE EVENT_SCHEMA = 'ozo_it_t6'"
    assert_output "e_nightly_noop"
    mariadb -e 'DROP DATABASE ozo_it_t6'
}

@test "7: a restore under a scratch name (the documented procedure) matches too" {
    restore ozo_it_main "$(dump_of "${MAIN_DIR}" ozo_it_main)" ozo_it_main_restore
    run diff "${BATS_FILE_TMPDIR}/before/ozo_it_main" <(bash "${FINGERPRINT}" ozo_it_main_restore)
    assert_success
    mariadb -e 'DROP DATABASE ozo_it_main_restore'
}

@test "8, 9 (M3): a mid-dump failure exits 1, leaves no file, logs err, and keeps that database's old dumps" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    mkdir -p "${dir}"
    touch -d '10 days ago' "${dir}/20000101-000000-ozo_it_broken-mysqldump.sql.bz2"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" 'MARIADB_DUMP_SKIP_DB="information_schema performance_schema sys"'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_failure 1
    run ls "${dir}"
    refute_output --regexp '[0-9]{8}-[0-9]{6}-ozo_it_broken-mysqldump\.sql\.bz2$'
    refute_output --partial '.partial'
    [ -f "${dir}/20000101-000000-ozo_it_broken-mysqldump.sql.bz2" ]
    [ -n "$(dump_of "${dir}" ozo_it_main)" ]
    run journal_since err
    assert_line "Error dumping ozo_it_broken"
}

@test "10 (S3): retention for ozo-it-hyphen leaves x-ozo-it-hyphen's old dumps alone" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    mkdir -p "${dir}"
    touch -d '10 days ago' "${dir}/20000101-000000-ozo-it-hyphen-mysqldump.sql.bz2" \
        "${dir}/20000101-000000-x-ozo-it-hyphen-mysqldump.sql.bz2"
    mariadb -e 'CREATE TABLE `x-ozo-it-hyphen`.gone (g INT); CREATE VIEW `x-ozo-it-hyphen`.z_bad AS SELECT g FROM `x-ozo-it-hyphen`.gone; DROP TABLE `x-ozo-it-hyphen`.gone'
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}"
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    mariadb -e 'DROP VIEW `x-ozo-it-hyphen`.z_bad'
    assert_failure 1
    [ ! -e "${dir}/20000101-000000-ozo-it-hyphen-mysqldump.sql.bz2" ]
    [ -f "${dir}/20000101-000000-x-ozo-it-hyphen-mysqldump.sql.bz2" ]
}

@test "11 (M5): a wrong password exits 1, logs error 1045 at err and writes nothing" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    mkdir -p "${dir}"
    touch -d '10 days ago' "${dir}/20000101-000000-ozo_it_main-mysqldump.sql.bz2"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" 'MARIADB_DUMP_PASS="wrong"'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_failure 1
    run ls "${dir}"
    assert_output "20000101-000000-ozo_it_main-mysqldump.sql.bz2"
    run journal_since err
    assert_output --partial "1045"
}

@test "12 (M1, D3): an account with the 1.0.2 README's grant still dumps, with a warning naming TRIGGER and EVENT" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" 'MARIADB_DUMP_USER="ozo_it_oldgrant"'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_success
    [ -n "$(dump_of "${dir}" ozo_it_main)" ]
    run journal_since warning
    assert_output --partial "lacks global privileges: TRIGGER, EVENT."
}

# Supplementary: sampling can miss a short-lived process. Test 13b and the
# unit test "MB-3" are the deterministic guards (REVIEW-2026-12-06-TESTS.md finding 3).
@test "13 (M4, MB-3, supplementary): no process's command line shows the password during a run (sampled every 50 ms)" {
    local dir="${BATS_TEST_TMPDIR}/dumps" pid seen=0 f
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}"
    MARIADB_DUMP_CONFIGURATION="${BATS_TEST_TMPDIR}/c.conf" bash "${SCRIPT}" &
    pid=$!
    while kill -0 "${pid}" 2> /dev/null
    do
        for f in /proc/[0-9]*/cmdline
        do
            if tr '\0' ' ' < "${f}" 2> /dev/null | grep -qF -- "${PASSWORD}"
            then
                seen=1
            fi
        done
        sleep 0.05
    done
    wait "${pid}"
    [ "${seen}" -eq 0 ]
}

@test "13b (M4, MB-3): the password is in no argument of any client call (every call recorded)" {
    local dir="${BATS_TEST_TMPDIR}/dumps" wrap="${BATS_TEST_TMPDIR}/wrap" log="${BATS_TEST_TMPDIR}/argv.raw" tool real
    mkdir -p "${wrap}"
    # A wrapper in front of each client program records its arguments, then runs the real one
    for tool in mariadb mariadb-dump mysql mysqldump my_print_defaults
    do
        if real="$(command -v "${tool}")"
        then
            printf '#!/bin/bash\nprintf "%%s\\0" "$0" "$@" >> %q\nexec %q "$@"\n' "${log}" "${real}" > "${wrap}/${tool}"
            chmod 0755 "${wrap}/${tool}"
        fi
    done
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}"
    run env PATH="${wrap}:${PATH}" bash -c 'umask 022; MARIADB_DUMP_CONFIGURATION="$1" exec bash "$2"' _ "${BATS_TEST_TMPDIR}/c.conf" "${SCRIPT}"
    assert_success
    # The wrappers saw the dump calls, so the check below means something
    run bash -c 'tr "\0" "\n" < "$1" | grep -cE "/(mariadb-dump|mysqldump)$"' _ "${log}"
    [ "${output}" -ge 1 ]
    run grep -caF -- "${PASSWORD}" "${log}"
    assert_output "0"
}

@test "14 (M4): /root/.my.cnf can't change the account (--defaults-file)" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    if [[ -e /root/.my.cnf ]]
    then
        mv /root/.my.cnf /root/.my.cnf.ozo-it-saved
    fi
    printf '[client]\nuser=nonexistent\n' > /root/.my.cnf
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}"
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    rm -f /root/.my.cnf
    if [[ -e /root/.my.cnf.ozo-it-saved ]]
    then
        mv /root/.my.cnf.ozo-it-saved /root/.my.cnf
    fi
    assert_success
    [ -n "$(dump_of "${dir}" ozo_it_main)" ]
}

@test "15 (M4 mode 3): socket authentication as root works with no user or password" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" 'MARIADB_DUMP_AUTH="socket"' 'MARIADB_DUMP_USER=""' 'MARIADB_DUMP_PASS=""'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_success
    run bash -c 'bzip2 -dc "$1" | tail -n 1' _ "$(dump_of "${dir}" ozo_it_main)"
    assert_output --regexp '^-- Dump completed'
}

@test "15c (D6): with no MARIADB_DUMP_AUTH, user or password, socket auth is the default; an open dump directory becomes 0700; the dump restores and matches" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    mkdir -p "${dir}"
    chmod 0755 "${dir}"
    {
        printf 'MARIADB_DUMP_DIR=%q\n' "${dir}"
        echo 'MARIADB_DUMP_SKIP_DB="information_schema performance_schema sys ozo_it_broken"'
        echo 'MARIADB_DUMP_KEEP_DAYS=3'
    } > "${BATS_TEST_TMPDIR}/c.conf"
    chmod 0600 "${BATS_TEST_TMPDIR}/c.conf"
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_success
    run stat -c %a "${dir}"
    assert_output "700"
    run journal_since warning
    assert_line --partial "was accessible to other users (mode 755); changed it to mode 0700."
    restore ozo_it_main "$(dump_of "${dir}" ozo_it_main)" ozo_it_main_restore
    run diff "${BATS_FILE_TMPDIR}/before/ozo_it_main" <(bash "${FINGERPRINT}" ozo_it_main_restore)
    assert_success
    mariadb -e 'DROP DATABASE ozo_it_main_restore'
}

@test "15d (D6): a socket account the server doesn't let OS root use fails with error 1698 and writes nothing" {
    local dir="${BATS_TEST_TMPDIR}/dumps"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" 'MARIADB_DUMP_AUTH="socket"' 'MARIADB_DUMP_SOCKET_USER="ozotest_it_nobody"' 'MARIADB_DUMP_PASS=""'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_failure 1
    run journal_since err
    assert_line --partial "1698"
    [ -z "$(dump_of "${dir}" ozo_it_main)" ]
}

@test "15e (D6): a least-privilege socket account (IDENTIFIED VIA unix_socket AS 'root', MariaDB 11.6+) dumps without root" {
    local version major minor dir="${BATS_TEST_TMPDIR}/dumps"
    version="$(mariadb -N -B -e 'SELECT VERSION()')"
    IFS=. read -r major minor _ <<< "${version}"
    mariadb -e "DROP USER IF EXISTS 'ozotest_it_socket'@'localhost'; CREATE USER 'ozotest_it_socket'@'localhost' IDENTIFIED VIA unix_socket AS 'root'; GRANT SELECT, SHOW VIEW, TRIGGER, RELOAD ON *.* TO 'ozotest_it_socket'@'localhost'"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" 'MARIADB_DUMP_AUTH="socket"' 'MARIADB_DUMP_SOCKET_USER="ozotest_it_socket"' 'MARIADB_DUMP_USER=""' 'MARIADB_DUMP_PASS=""'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    mariadb -e "DROP USER IF EXISTS 'ozotest_it_socket'@'localhost'"
    if (( major > 11 || (major == 11 && minor >= 6) ))
    then
        assert_success
        run bash -c 'bzip2 -dc "$1" | tail -n 1' _ "$(dump_of "${dir}" ozo_it_main)"
        assert_output --regexp '^-- Dump completed'
        # EVENT is left out of the grant on purpose: the warning naming it proves the run used this account, not root
        run journal_since warning
        assert_line --partial "lacks global privileges: EVENT."
    else
        # Before 11.6 the unix_socket plugin ignores the AS string, so OS root can't log in as another account (documented in the README)
        echo "# ${version}: before 11.6, so the login must fail" >&3
        assert_failure 1
        run journal_since err
        assert_line --partial "1698"
    fi
}

@test "15f (D8): a second run while the lock is held exits 1 and logs an error" {
    local dir="${BATS_TEST_TMPDIR}/dumps" lock=/run/lock/ozo-mariadb-backup.lock
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}"
    # Hold the lock on file descriptor 7 of this shell while the script runs
    exec 7>> "${lock}"
    flock -n 7
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    exec 7>&-
    assert_failure 1
    run journal_since err
    assert_line "Another OZO MariaDB Backup run is in progress (lock ${lock} is held); not starting."
    [ ! -e "${dir}" ]
}

@test "15b (M4 mode 2): an operator option file (0600) works" {
    local dir="${BATS_TEST_TMPDIR}/dumps" opt="${BATS_TEST_TMPDIR}/backup.cnf" bs="\\" p
    p="${PASSWORD//"${bs}"/"${bs}${bs}"}"
    p="${p//\"/"${bs}\""}"
    printf '[client]\nuser="ozo_it_backup"\npassword="%s"\n' "${p}" > "${opt}"
    chmod 0600 "${opt}"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}" "MARIADB_DUMP_OPTION_FILE=\"${opt}\"" 'MARIADB_DUMP_PASS=""'
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    assert_success
    [ -n "$(dump_of "${dir}" ozo_it_main)" ]
}

@test "16 (M3): a full disk exits 1, leaves no partial file and keeps the completed dumps" {
    local dir="${BATS_TEST_TMPDIR}/small"
    mkdir -p "${dir}"
    mount -t tmpfs -o size=64k,mode=0700 ozo-it-small "${dir}"
    write_config "${BATS_TEST_TMPDIR}/c.conf" "${dir}"
    run_backup "${BATS_TEST_TMPDIR}/c.conf"
    local listing
    listing="$(ls -A "${dir}")"
    umount "${dir}"
    [ "${status}" -eq 1 ]
    [[ "${listing}" != *.partial* ]]
    [[ "${listing}" != *-ozo_it_main-mysqldump.sql.bz2* ]]
    [[ "${listing}" == *-info-mysqldump.sql.bz2* ]]
}

@test "17 (DeBrA, cross-version): dumps made on another server version restore here and match the source's fingerprints" {
    if [[ -z "${OZO_IT_FOREIGN_DUMPS:-}" ]]
    then
        skip "set OZO_IT_FOREIGN_DUMPS to a directory of dumps from another server (see tests/integration/cross-version.sh)"
    fi
    local db file
    echo "# dumps from: $(bzip2 -dc "$(dump_of "${OZO_IT_FOREIGN_DUMPS}" ozo_it_main)" | sed -n 's/^-- Server version[[:space:]]*//p')" >&3
    echo "# restored on: $(mariadb -N -B -e 'SELECT VERSION()')" >&3
    for db in "${FIXTURE_DBS[@]}"
    do
        file="$(dump_of "${OZO_IT_FOREIGN_DUMPS}" "${db}")"
        [ -n "${file}" ]
        [ "$(printf '%s\n' "${file}" | grep -c .)" -eq 1 ]
        [ -f "${OZO_IT_FOREIGN_DUMPS}/${db}.fingerprint" ]
        restore "${db}" "${file}" ozo_it_xv
        run diff "${OZO_IT_FOREIGN_DUMPS}/${db}.fingerprint" <(bash "${FINGERPRINT}" ozo_it_xv)
        assert_success
    done
    mariadb -e 'DROP DATABASE ozo_it_xv'
}
