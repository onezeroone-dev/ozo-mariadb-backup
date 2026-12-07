#!/usr/bin/env bats
# Unit tests for ozo-mariadb-backup.sh with stubbed clients; no database needed.
# Run: bats tests/unit
# Each test names the review finding it guards (REVIEW-2026-12-06-*.md).

load helpers

setup() {
    common_setup
}

# --- Happy path and output -------------------------------------------------

@test "a successful run exits 0 and writes one complete .sql.bz2 per database" {
    export STUB_DATABASES=$'alpha\nbeta'
    run_script
    assert_success
    local f n=0
    for f in "${DUMP_DIR}"/*
    do
        n=$((n + 1))
        [[ "$(basename "${f}")" =~ ^[0-9]{8}-[0-9]{6}-(alpha|beta)-mysqldump\.sql\.bz2$ ]]
        run bash -c 'bzip2 -dc "$1" | tail -n 1' _ "${f}"
        assert_output --regexp '^-- Dump completed'
    done
    [ "${n}" -eq 2 ]
}

@test "a run prints nothing, so cron sends no mail" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    assert_output ""
}

@test "every message is logged with the tag ozo-mariadb-backup, which journalctl -t can find (1.0.x tag had spaces)" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    [[ -s "${STUB_DIR}/logger.tags" ]]
    run sort -u "${STUB_DIR}/logger.tags"
    assert_output "ozo-mariadb-backup"
}

@test "the start and finish messages are logged" {
    export STUB_DATABASES=alpha
    run_script
    run logged info
    assert_line "OZO MariaDB Backup process starting."
    assert_line "Successfully dumped database alpha."
    assert_line "Finished MariaDB Backup with success."
    assert_line "OZO MariaDB Backup process complete."
}

@test "the default configuration path is unchanged and only an environment override changes it" {
    run grep -c 'MARIADB_DUMP_CONFIGURATION="${MARIADB_DUMP_CONFIGURATION:-/etc/ozo-mariadb-backup.conf}"' "${SCRIPT}"
    assert_output "1"
}

# --- Failures are failures (DeBrA M3, M5; PaulBlart MB-5) -------------------

@test "M3: a failed dump exits 1, leaves no partial file and logs the error at err" {
    export STUB_DATABASES=$'alpha\nbroken'
    export STUB_DUMP_FAIL=broken
    run_script
    assert_failure 1
    run ls "${DUMP_DIR}"
    assert_output --regexp '^[0-9]{8}-[0-9]{6}-alpha-mysqldump\.sql\.bz2$'
    run logged err
    assert_line "Error dumping broken"
    assert_line --partial "Access denied (1044)"
}

@test "M3: a dump without the 'Dump completed' trailer counts as failed and is removed" {
    export STUB_DATABASES=cut
    export STUB_DUMP_NOTRAILER=cut
    run_script
    assert_failure 1
    run ls -A "${DUMP_DIR}"
    assert_output ""
}

@test "M3: a failure of bzip2 fails the dump (pipefail)" {
    export STUB_DATABASES=alpha
    write_stub bzip2 'cat > /dev/null; exit 1'
    run_script
    assert_failure 1
    run ls -A "${DUMP_DIR}"
    assert_output ""
}

@test "M3: a failed dump does not delete that database's older dumps" {
    export STUB_DATABASES=broken
    export STUB_DUMP_FAIL=broken
    mkdir -p "${DUMP_DIR}"
    touch -d '10 days ago' "${DUMP_DIR}/20000101-000000-broken-mysqldump.sql.bz2"
    run_script
    assert_failure 1
    [ -f "${DUMP_DIR}/20000101-000000-broken-mysqldump.sql.bz2" ]
}

@test "M5: a login failure exits 1 and logs the client's error at err" {
    export STUB_DATABASES=alpha
    export STUB_LIST_RC=1
    run_script
    assert_failure 1
    run logged err
    assert_line --partial "ERROR 1045"
}

@test "MB-5: the final failure message is logged at err, not info" {
    export STUB_DATABASES=broken
    export STUB_DUMP_FAIL=broken
    run_script
    assert_failure 1
    run logged err
    assert_line "Finished MariaDB Backup with errors."
}

@test "the service check fails the run when no database service is active" {
    export STUB_DATABASES=alpha
    export STUB_SYSTEMCTL_RC=3
    run_script
    assert_failure 1
    run logged err
    assert_line "MariaDB service is not running."
}

@test "a missing configuration file exits 1" {
    rm -f "${CONFIG}"
    run_script
    assert_failure 1
    run logged err
    assert_line --partial "Missing configuration file"
}

@test "an invalid MARIADB_DUMP_KEEP_DAYS still dumps, deletes nothing and exits 1" {
    write_config 'MARIADB_DUMP_KEEP_DAYS="three"'
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch -d '10 days ago' "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2"
    run_script
    assert_failure 1
    [ -f "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2" ]
    run bash -c 'ls "$1" | grep -c -- "-alpha-mysqldump.sql.bz2$"' _ "${DUMP_DIR}"
    assert_output "2"
}

# --- Credentials (DeBrA M4; PaulBlart MB-2, MB-3, MB-7) ---------------------

@test "MB-3: the password never appears in any program's arguments" {
    write_config 'MARIADB_DUMP_PASS="S3cr3tTok pa$$ \"q\" '"'"'a'"'"' \b #;"'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run grep -c -a S3cr3tTok "${STUB_DIR}/argv.raw"
    assert_output "0"
}

@test "M4: the credentials go in a private option file passed first, with --defaults-file" {
    write_config "MARIADB_DUMP_PASS='S3cr3tTok pa\$\$ \"q\" \\b #;'"
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run grep -v -E '^(mariadb|mariadb-dump) \[--defaults-file=[^]]+\]' "${STUB_DIR}/calls.log"
    assert_output ""
    run cat "${STUB_DIR}/optfile.mode"
    assert_output "600"
    run cat "${STUB_DIR}/optfile.last"
    assert_line --index 0 '[client]'
    assert_line --index 1 'user="mysql-backup"'
    assert_line --index 2 'password="S3cr3tTok pa$$ \"q\" \\b #;"'
}

@test "M4: the temporary option file and work directory are removed after the run" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run ls -A "${TEST_TMP}"
    assert_output ""
}

@test "M4: the system client settings' socket is kept, but not their user or password" {
    write_stub my_print_defaults 'printf "%s\n" "--user=intruder" "--password=x" "--socket=/run/odd dir/mysql.sock" "--port=3307"'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_line 'socket="/run/odd dir/mysql.sock"'
    assert_line 'port="3307"'
    refute_line --partial intruder
    refute_line 'password="x"'
}

@test "M4 mode 3: MARIADB_DUMP_AUTH=socket connects as root over the socket with no password and needs no user or password settings" {
    write_config 'MARIADB_DUMP_AUTH="socket"' 'MARIADB_DUMP_USER=""' 'MARIADB_DUMP_PASS=""'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_output $'[client]\nuser="root"\nprotocol=socket'
}

# --- Authentication default (decided by the human, 2026-12-07) --------------

@test "D6: with MARIADB_DUMP_AUTH unset and no user or password, socket authentication is used" {
    write_config 'MARIADB_DUMP_USER=""' 'MARIADB_DUMP_PASS=""'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_output $'[client]\nuser="root"\nprotocol=socket'
    run logged err
    assert_output ""
}

@test "D6: with MARIADB_DUMP_AUTH unset, a 1.0.x configuration (user and password set) keeps password authentication" {
    # write_config writes a 1.0.x-style configuration: user and password, no MARIADB_DUMP_AUTH
    run grep -c MARIADB_DUMP_AUTH "${CONFIG}"
    assert_output "0"
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_line 'user="mysql-backup"'
    assert_line 'password="S3cr3tTok"'
    refute_line 'protocol=socket'
}

@test "D6: with MARIADB_DUMP_AUTH unset, a user name without a password is still password mode and refused" {
    write_config 'MARIADB_DUMP_PASS=""'
    run_script
    assert_failure 1
    run logged err
    assert_line "User-defined variable MARIADB_DUMP_PASS is not set."
}

@test "D6: with MARIADB_DUMP_AUTH unset, a password without a user name is still password mode and refused, not socket mode" {
    write_config 'MARIADB_DUMP_USER=""'
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "User-defined variable MARIADB_DUMP_USER is not set."
    if [[ -e "${STUB_DIR}/optfile.last" ]]
    then
        run grep -c 'protocol=socket' "${STUB_DIR}/optfile.last"
        assert_output "0"
    fi
}

@test "D6: MARIADB_DUMP_AUTH=password is honoured explicitly" {
    write_config 'MARIADB_DUMP_AUTH="password"'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_line 'password="S3cr3tTok"'
}

@test "D6: MARIADB_DUMP_SOCKET_USER names the socket account" {
    write_config 'MARIADB_DUMP_AUTH="socket"' 'MARIADB_DUMP_USER=""' 'MARIADB_DUMP_PASS=""' 'MARIADB_DUMP_SOCKET_USER="ozo-mariadb-backup"'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_output $'[client]\nuser="ozo-mariadb-backup"\nprotocol=socket'
}

@test "D6: socket mode keeps the system socket path but not a host, port or protocol that would leave the socket" {
    write_stub my_print_defaults 'printf "%s\n" "--user=intruder" "--host=127.0.0.1" "--port=3307" "--protocol=tcp" "--socket=/run/odd dir/mysql.sock"'
    write_config 'MARIADB_DUMP_AUTH="socket"'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_output $'[client]\nuser="root"\nprotocol=socket\nsocket="/run/odd dir/mysql.sock"'
}

@test "D6: socket mode with a password still set warns that the password is unused, and never writes it" {
    write_config 'MARIADB_DUMP_AUTH="socket"'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run logged warning
    assert_line --partial "MARIADB_DUMP_PASS is set but not used with socket authentication"
    run grep -c S3cr3tTok "${STUB_DIR}/optfile.last"
    assert_output "0"
}

@test "D6: the shipped configuration uses socket authentication" {
    cp "${BATS_TEST_DIRNAME}/../../ozo-mariadb-backup.conf" "${CONFIG}"
    sed -i "s|^MARIADB_DUMP_DIR=.*|MARIADB_DUMP_DIR=\"${DUMP_DIR}\"|" "${CONFIG}"
    chmod 0600 "${CONFIG}"
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run cat "${STUB_DIR}/optfile.last"
    assert_output $'[client]\nuser="root"\nprotocol=socket'
    run logged warning
    refute_output --partial "MARIADB_DUMP_PASS"
}

@test "M4 mode 2: MARIADB_DUMP_OPTION_FILE is passed as --defaults-file and needs no user or password settings" {
    local opt="${BATS_TEST_TMPDIR}/backup.cnf"
    printf '[client]\nuser="op"\npassword="pw"\n' > "${opt}"
    chmod 0600 "${opt}"
    write_config "MARIADB_DUMP_OPTION_FILE=\"${opt}\"" 'MARIADB_DUMP_USER=""' 'MARIADB_DUMP_PASS=""'
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run grep -c -F -- "--defaults-file=${opt}" "${STUB_DIR}/calls.log"
    refute_output "0"
}

@test "M4 mode 2: an option file readable by other users is refused" {
    local opt="${BATS_TEST_TMPDIR}/backup.cnf"
    printf '[client]\nuser="op"\npassword="pw"\n' > "${opt}"
    chmod 0644 "${opt}"
    write_config "MARIADB_DUMP_OPTION_FILE=\"${opt}\""
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    [ ! -f "${STUB_DIR}/calls.log" ]
    run logged err
    assert_line --partial "must be owned by user ID"
}

@test "M4: an unknown MARIADB_DUMP_AUTH value is refused" {
    write_config 'MARIADB_DUMP_AUTH="kerberos"'
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line --partial 'MARIADB_DUMP_AUTH must be'
}

@test "M4: MARIADB_DUMP_OPTION_FILE and MARIADB_DUMP_AUTH=socket together are refused" {
    local opt="${BATS_TEST_TMPDIR}/backup.cnf"
    printf '[client]\n' > "${opt}"
    chmod 0600 "${opt}"
    write_config "MARIADB_DUMP_OPTION_FILE=\"${opt}\"" 'MARIADB_DUMP_AUTH="socket"'
    run_script
    assert_failure 1
}

@test "M4: a missing password in password mode is refused (as in 1.0.2)" {
    write_config 'MARIADB_DUMP_PASS=""'
    run_script
    assert_failure 1
    run logged err
    assert_line "User-defined variable MARIADB_DUMP_PASS is not set."
}

@test "MB-2: a configuration file readable by other users logs a warning" {
    chmod 0644 "${CONFIG}"
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run logged warning
    assert_line --partial "is readable by other users (mode 644)"
}

@test "MB-7: a configuration file writable by other users is not sourced" {
    write_config "touch \"${BATS_TEST_TMPDIR}/sourced\""
    chmod 0666 "${CONFIG}"
    run_script
    assert_failure 1
    [ ! -e "${BATS_TEST_TMPDIR}/sourced" ]
}

@test "MB-7: a configuration file owned by another user is not sourced (root only)" {
    if [[ "${EUID}" -ne 0 ]]
    then
        skip "needs root to chown the file"
    fi
    write_config "touch \"${BATS_TEST_TMPDIR}/sourced\""
    chown 65534 "${CONFIG}"
    run_script
    assert_failure 1
    [ ! -e "${BATS_TEST_TMPDIR}/sourced" ]
}

# --- File modes (PaulBlart MB-1) --------------------------------------------

@test "MB-1: a new dump directory is 0700 and dumps are 0600, even under umask 022" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run stat -c %a "${DUMP_DIR}"
    assert_output "700"
    run bash -c 'stat -c %a "$1"/*' _ "${DUMP_DIR}"
    assert_output "600"
}

@test "MB-1: existing dumps readable by others are made private" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch "${DUMP_DIR}/20261201-040000-old-mysqldump.sql.bz2" "${DUMP_DIR}/20261201-040000-old-mysqldump.sql"
    chmod 0644 "${DUMP_DIR}"/*
    run_script
    assert_success
    run bash -c 'stat -c %a "$1"/*old*' _ "${DUMP_DIR}"
    assert_output $'600\n600'
}

@test "D7: an existing open dump directory holding only dumps is made 0700, with a warning" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}/lost+found"
    touch "${DUMP_DIR}/20261201-040000-old-mysqldump.sql.bz2"
    chmod 0755 "${DUMP_DIR}"
    run_script
    assert_success
    run stat -c %a "${DUMP_DIR}"
    assert_output "700"
    run logged warning
    assert_line "Dump directory ${DUMP_DIR} was accessible to other users (mode 755); changed it to mode 0700."
}

@test "D7: an empty open dump directory is made 0700" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    chmod 0750 "${DUMP_DIR}"
    run_script
    assert_success
    run stat -c %a "${DUMP_DIR}"
    assert_output "700"
}

@test "D7: an open dump directory holding other files may be shared and is warned about, not changed" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch "${DUMP_DIR}/someone-elses-file"
    chmod 0755 "${DUMP_DIR}"
    run_script
    assert_success
    run stat -c %a "${DUMP_DIR}"
    assert_output "755"
    run logged warning
    assert_line --partial "is accessible to other users (mode 755) and holds other files, so it was not changed"
}

@test "D7: a sticky open dump directory (such as /tmp) is not changed" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    chmod 1777 "${DUMP_DIR}"
    run_script
    assert_success
    run stat -c %a "${DUMP_DIR}"
    assert_output "1777"
    run logged warning
    assert_line --partial "so it was not changed"
}

@test "D7: a dump directory that can't be made 0700 is a warning, and the dumps still run" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    chmod 0755 "${DUMP_DIR}"
    write_stub chmod 'case "$*" in *0700*) exit 1 ;; esac; exec "'"${SYS_BIN}"'/chmod" "$@"'
    run_script
    assert_success
    run logged warning
    assert_line "Dump directory ${DUMP_DIR} is accessible to other users (mode 755) and could not be changed to mode 0700; dump files are kept private."
    [ -s "${STUB_DIR}/dumped.log" ]
}

# --- Overlapping runs (decided by the human, 2026-12-07) --------------------

@test "D8: a second run while the lock is held exits 1, logs an error and dumps nothing" {
    export STUB_DATABASES=alpha
    exec 8>> "${LOCK_FILE}"
    flock -n 8
    run_script
    exec 8>&-
    assert_failure 1
    run logged err
    assert_line "Another OZO MariaDB Backup run is in progress (lock ${LOCK_FILE} is held); not starting."
    [ ! -e "${STUB_DIR}/dumped.log" ]
    [ -z "$(ls -A "${TEST_TMP}")" ]
}

@test "D8: the lock is released when a run ends, so the next run proceeds" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run flock -n "${LOCK_FILE}" true
    assert_success
    run_script
    assert_success
}

@test "D8: a lock file that can't be opened exits 1 and dumps nothing" {
    export STUB_DATABASES=alpha
    LOCK_FILE="${BATS_TEST_TMPDIR}/no-such-dir/ozo-mariadb-backup.lock"
    run_script
    assert_failure 1
    run logged err
    assert_line "Unable to open lock file ${LOCK_FILE}."
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "D8: a missing flock exits 1 and dumps nothing" {
    rm -f "${SYS_BIN}/flock"
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "Missing flock binary."
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "D8: the default lock file is /run/lock/ozo-mariadb-backup.lock and only an environment override changes it" {
    run bash -c 'unset OZO_MARIADB_BACKUP_LOCKFILE; source "$1"; printf "%s" "${LOCK_FILE}"' _ "${SCRIPT}"
    assert_output "/run/lock/ozo-mariadb-backup.lock"
}

# --- Dump options (DeBrA M1, M2, S1; D3) ------------------------------------

@test "M2/S1: dumps use utf8mb4, a single transaction, routines and triggers, and keep --flush-logs (D3)" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run dump_calls
    assert_output --partial "[--default-character-set=utf8mb4]"
    assert_output --partial "[--single-transaction]"
    assert_output --partial "[--routines]"
    assert_output --partial "[--triggers]"
    assert_output --partial "[--flush-logs]"
    assert_output --partial "[--ignore-table=mysql.event]"
    refute_output --partial "[--default-character-set=utf8]"
}

@test "M1: events are dumped when the account has EVENT" {
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run dump_calls
    assert_output --partial "[--events]"
    run logged warning
    refute_output --partial "lacks global privileges"
}

@test "M1/D3: missing TRIGGER and EVENT are warned about with the GRANT, events are left out and the run succeeds" {
    export STUB_DATABASES=alpha
    export STUB_PRIVILEGES=$'USAGE\nSELECT\nRELOAD\nLOCK TABLES\nSHOW VIEW'
    run_script
    assert_success
    run dump_calls
    refute_output --partial "[--events]"
    run logged warning
    assert_line --partial "lacks global privileges: TRIGGER, EVENT."
    assert_line --partial "GRANT TRIGGER, EVENT ON *.*"
}

@test "M1/D3: a failed privilege check is a warning, and events are left out" {
    export STUB_DATABASES=alpha
    export STUB_PRIV_RC=1
    run_script
    assert_success
    run dump_calls
    refute_output --partial "[--events]"
}

@test "S5: non-InnoDB tables are named in a warning" {
    export STUB_DATABASES=alpha
    export STUB_NONTX=$'alpha\tcounter (Aria)'
    run_script
    assert_success
    run logged warning
    assert_line "Database alpha has tables that are not InnoDB and may be inconsistent in the dump: counter (Aria)"
}

@test "S1: the MySQL client names are used when the MariaDB names are missing" {
    rm -f "${STUB_BIN}/mariadb" "${STUB_BIN}/mariadb-dump"
    export STUB_DATABASES=alpha
    run_script
    assert_success
    run dump_calls
    assert_output --regexp '^mysqldump '
}

# --- Database names (DeBrA S4, PaulBlart MB-4) ------------------------------

@test "S4: a database named 'info' is dumped (no substring match on the skip list)" {
    export STUB_DATABASES=$'info\ninformation_schema\nperformance_schema\nschema'
    run_script
    assert_success
    run cat "${STUB_DIR}/dumped.log"
    assert_output $'info\nschema'
}

@test "S4: skipped databases are logged as warnings" {
    export STUB_DATABASES=$'alpha\nsys'
    run_script
    run logged warning
    assert_line "Database sys found in MARIADB_DUMP_SKIP_DB; skipping."
}

@test "MB-4: a database name with a space is dumped as one database" {
    export STUB_DATABASES='my db'
    run_script
    assert_success
    run cat "${STUB_DIR}/dumped.log"
    assert_output 'my db'
    run ls "${DUMP_DIR}"
    assert_output --regexp '^[0-9]{8}-[0-9]{6}-my db-mysqldump\.sql\.bz2$'
}

@test "MB-4: a database name that looks like an option is passed after --, as a name" {
    export STUB_DATABASES='--result-file=x'
    run_script
    assert_success
    run dump_calls
    assert_output --partial "[--] [--result-file=x]"
}

@test "MB-4: a database name with a slash is refused and fails the run" {
    export STUB_DATABASES=$'alpha\na/b'
    run_script
    assert_failure 1
    run cat "${STUB_DIR}/dumped.log"
    assert_output 'alpha'
}

# --- Retention (DeBrA S3) ---------------------------------------------------

@test "S3: retention deletes only this database's old dumps, not another database whose name ends the same" {
    export STUB_DATABASES=$'foo\nx-foo'
    export STUB_DUMP_FAIL=x-foo
    mkdir -p "${DUMP_DIR}"
    touch -d '10 days ago' "${DUMP_DIR}/20000101-000000-foo-mysqldump.sql.bz2" \
        "${DUMP_DIR}/20000101-000000-foo-mysqldump.sql" \
        "${DUMP_DIR}/20000101-000000-x-foo-mysqldump.sql.bz2"
    touch -d '1 day ago' "${DUMP_DIR}/20000102-000000-foo-mysqldump.sql.bz2"
    run_script
    assert_failure 1
    [ ! -e "${DUMP_DIR}/20000101-000000-foo-mysqldump.sql.bz2" ]
    [ ! -e "${DUMP_DIR}/20000101-000000-foo-mysqldump.sql" ]
    [ -f "${DUMP_DIR}/20000102-000000-foo-mysqldump.sql.bz2" ]
    [ -f "${DUMP_DIR}/20000101-000000-x-foo-mysqldump.sql.bz2" ]
}

@test "S3: glob characters in a database name don't widen retention" {
    export STUB_DATABASES='a*'
    mkdir -p "${DUMP_DIR}"
    touch -d '10 days ago' "${DUMP_DIR}/20000101-000000-ab-mysqldump.sql.bz2" \
        "${DUMP_DIR}/20000101-000000-a*-mysqldump.sql.bz2"
    run_script
    assert_success
    [ -f "${DUMP_DIR}/20000101-000000-ab-mysqldump.sql.bz2" ]
    [ ! -e "${DUMP_DIR}/20000101-000000-a*-mysqldump.sql.bz2" ]
}

@test "S3: retention keeps files not older than MARIADB_DUMP_KEEP_DAYS" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch -d '2 days ago' "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2"
    touch -d '5 days ago' "${DUMP_DIR}/20000102-000000-alpha-mysqldump.sql.bz2"
    run_script
    assert_success
    [ -f "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2" ]
    [ ! -e "${DUMP_DIR}/20000102-000000-alpha-mysqldump.sql.bz2" ]
}

# --- Error paths (Contesta's test audit, REVIEW-2026-12-06-TESTS.md finding 4) ---

@test "a user name or password with a line break is refused" {
    write_config "MARIADB_DUMP_PASS=\$'two\nlines'"
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "MARIADB_DUMP_USER and MARIADB_DUMP_PASS must not contain a line break."
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "M4 mode 2: a MARIADB_DUMP_OPTION_FILE that doesn't exist is refused" {
    write_config "MARIADB_DUMP_OPTION_FILE=\"${BATS_TEST_TMPDIR}/missing.cnf\""
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "MARIADB_DUMP_OPTION_FILE ${BATS_TEST_TMPDIR}/missing.cnf does not exist."
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "an unset MARIADB_DUMP_DIR is refused" {
    write_config 'MARIADB_DUMP_DIR=""'
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "User-defined variable MARIADB_DUMP_DIR is not set."
    assert_line "Configuration did not validate"
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "a dump directory that can't be created fails the run" {
    touch "${BATS_TEST_TMPDIR}/afile"
    write_config "MARIADB_DUMP_DIR=\"${BATS_TEST_TMPDIR}/afile/dumps\""
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "Output directory not found and could not be created"
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "no client programs at all fails the run" {
    rm -f "${STUB_BIN}/mariadb" "${STUB_BIN}/mariadb-dump" "${STUB_BIN}/mysql" "${STUB_BIN}/mysqldump"
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "Missing mariadb and mariadb-dump (or mysql and mysqldump) binaries."
}

@test "a missing required program (tail) fails the run" {
    rm -f "${SYS_BIN}/tail"
    export STUB_DATABASES=alpha
    run_script
    assert_failure 1
    run logged err
    assert_line "Missing tail binary."
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

@test "no databases found is a warning and exits 1" {
    unset STUB_DATABASES
    run_script
    assert_failure 1
    run logged warning
    assert_line "No databases found."
    run logged err
    assert_line "Finished MariaDB Backup with errors."
}

@test "a client's error output is logged up to 20 lines, then '(further lines omitted)'" {
    export STUB_DATABASES=alpha
    write_stub mariadb-dump 'for ((i = 1; i <= 25; i++)); do echo "problem ${i}" >&2; done; exit 2'
    run_script
    assert_failure 1
    run logged err
    assert_line "mariadb-dump (alpha): problem 1"
    assert_line "mariadb-dump (alpha): problem 20"
    refute_line "mariadb-dump (alpha): problem 21"
    assert_line "mariadb-dump (alpha): (further lines omitted)"
}

@test "S3: a dump exactly MARIADB_DUMP_KEEP_DAYS days old is kept, one day older is deleted" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch -d '72 hours ago' "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2"
    touch -d '96 hours ago' "${DUMP_DIR}/20000102-000000-alpha-mysqldump.sql.bz2"
    run_script
    assert_success
    [ -f "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2" ]
    [ ! -e "${DUMP_DIR}/20000102-000000-alpha-mysqldump.sql.bz2" ]
}

@test "S3: MARIADB_DUMP_KEEP_DAYS=0 deletes dumps a day old or more and keeps today's" {
    write_config 'MARIADB_DUMP_KEEP_DAYS=0'
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch -d '12 hours ago' "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2"
    touch -d '25 hours ago' "${DUMP_DIR}/20000102-000000-alpha-mysqldump.sql.bz2"
    run_script
    assert_success
    [ -f "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2" ]
    [ ! -e "${DUMP_DIR}/20000102-000000-alpha-mysqldump.sql.bz2" ]
    run bash -c 'ls "$1" | grep -c -- "-alpha-mysqldump.sql.bz2$"' _ "${DUMP_DIR}"
    assert_output "2"
}

@test "S5: a failed non-InnoDB query gives no warning and doesn't fail the run" {
    export STUB_DATABASES=alpha
    export STUB_NONTX=$'alpha\tlegacy (Aria)'
    export STUB_NONTX_RC=1
    run_script
    assert_success
    run logged warning
    refute_output --partial "not InnoDB"
    [ -n "$(ls "${DUMP_DIR}")" ]
}

@test "MB-1: existing dumps that can't be made private fail the run before any dump" {
    export STUB_DATABASES=alpha
    mkdir -p "${DUMP_DIR}"
    touch "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2"
    chmod 0644 "${DUMP_DIR}/20000101-000000-alpha-mysqldump.sql.bz2"
    write_stub chmod 'case "$*" in *go-rwx*) exit 1 ;; esac; exec "'"${SYS_BIN}"'/chmod" "$@"'
    run_script
    assert_failure 1
    run logged err
    assert_line "Could not remove group and other permissions from existing dump files in ${DUMP_DIR}."
    assert_line "Output directory not found and could not be created"
    [ ! -e "${STUB_DIR}/dumped.log" ]
}

# --- Helper functions -------------------------------------------------------

@test "ozo-option-value quotes and escapes backslashes and double quotes" {
    source "${SCRIPT}"
    run ozo-option-value 'a b\c"d$e'"'"'#;'
    assert_output '"a b\\c\"d$e'"'"'#;"'
}

@test "ozo-glob-escape escapes glob characters" {
    source "${SCRIPT}"
    run ozo-glob-escape 'a*b?c[d\e'
    assert_output 'a\*b\?c\[d\\e'
}

@test "sourcing the script defines its functions without running it" {
    run bash -c 'source "$1" && declare -F main' _ "${SCRIPT}"
    assert_success
    assert_output "main"
}
