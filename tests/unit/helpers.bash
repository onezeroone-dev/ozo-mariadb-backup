# shellcheck shell=bash
# Stub bodies are single-quoted on purpose: they expand when the stub runs.
# shellcheck disable=SC2016,SC2119,SC2120
# Shared setup for the unit tests: stub programs on a private PATH, a test
# configuration, and helpers to run the script. No database server is needed.
#
# Stubs (in $STUB_BIN) record what they were called with in $STUB_DIR:
#   calls.log    one line per client or dump call: name and [arguments]
#   argv.raw     every argument of every client or dump call, NUL-separated
#   dumped.log   the database name each dump call was given
#   logger.log   one line per log message: priority<TAB>message
#   logger.tags  the -t tag of each log message, one per line
#   optfile.last the --defaults-file the last client or dump call was given,
#                and optfile.mode its mode at that moment
# They are steered by environment variables:
#   STUB_DATABASES       newline-separated database list (default: none)
#   STUB_LIST_RC         if set, listing databases fails with this exit status
#   STUB_PRIVILEGES      newline-separated global privileges of the account
#   STUB_PRIV_RC         if set, the privilege query fails with this status
#   STUB_NONTX           tab-separated "schema<TAB>tables" lines
#   STUB_NONTX_RC        if set, the non-InnoDB table query fails with this status
#   STUB_DUMP_FAIL       newline-separated databases whose dump fails (exit 2)
#   STUB_DUMP_NOTRAILER  newline-separated databases dumped without the trailer
#   STUB_SYSTEMCTL_RC    exit status of "systemctl is-active" (default 0)
#
# Real programs come from $SYS_BIN, a directory of links to a fixed list of
# system tools, so a real mariadb on the test machine is never reached.

# The script under test; OZO_TEST_SCRIPT points the suite at another copy
# (used to show that the tests fail on version 1.0.2).
SCRIPT="${OZO_TEST_SCRIPT:-${BATS_TEST_DIRNAME}/../../ozo-mariadb-backup.sh}"

common_setup() {
    bats_load_library bats-support
    bats_load_library bats-assert

    STUB_BIN="${BATS_TEST_TMPDIR}/bin"
    SYS_BIN="${BATS_TEST_TMPDIR}/sys"
    STUB_DIR="${BATS_TEST_TMPDIR}/stub"
    DUMP_DIR="${BATS_TEST_TMPDIR}/dumps"
    TEST_TMP="${BATS_TEST_TMPDIR}/tmp"
    CONFIG="${BATS_TEST_TMPDIR}/ozo-mariadb-backup.conf"
    LOCK_FILE="${BATS_TEST_TMPDIR}/ozo-mariadb-backup.lock"
    mkdir -p "${STUB_BIN}" "${SYS_BIN}" "${STUB_DIR}" "${TEST_TMP}"
    export STUB_DIR

    local tool path
    for tool in basename bash bzip2 cat chmod chown cp cut date env find flock grep head id ls mkdir mktemp mv rm sed sleep stat tail touch tr which
    do
        if path="$(command -v "${tool}")" && [[ "${path}" == /* ]]
        then
            ln -s "${path}" "${SYS_BIN}/${tool}"
        fi
    done

    write_client_stub mariadb
    write_client_stub mysql
    write_dump_stub mariadb-dump
    write_dump_stub mysqldump
    write_stub systemctl 'exit "${STUB_SYSTEMCTL_RC:-0}"'
    write_stub logger '
p=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -p) p="$2"; shift 2 ;;
        -t) printf "%s\n" "$2" >> "${STUB_DIR}/logger.tags"; shift 2 ;;
        --) shift; break ;;
        *) break ;;
    esac
done
printf "%s\t%s\n" "${p}" "$*" >> "${STUB_DIR}/logger.log"'

    write_config
}

# write_stub NAME BODY: a bash script in $STUB_BIN.
write_stub() {
    printf '#!%s\n%s\n' "$(command -v bash)" "$2" > "${STUB_BIN}/$1"
    chmod 0755 "${STUB_BIN}/$1"
}

# Shared recording code for the client and dump stubs.
STUB_RECORD='
{ printf "%s" "$(basename "$0")"; printf " [%s]" "$@"; printf "\n"; } >> "${STUB_DIR}/calls.log"
printf "%s\0" "$0" "$@" >> "${STUB_DIR}/argv.raw"
for a in "$@"; do
    case "$a" in
        --defaults-file=*)
            f="${a#--defaults-file=}"
            cp "$f" "${STUB_DIR}/optfile.last"
            stat -c %a "$f" > "${STUB_DIR}/optfile.mode"
            ;;
    esac
done'

write_client_stub() {
    write_stub "$1" "${STUB_RECORD}"'
all="$*"
case "${all}" in
    *SCHEMATA*|*"show databases"*)
        if [ -n "${STUB_LIST_RC:-}" ]; then
            echo "ERROR 1045 (28000): Access denied for user (using password: YES)" >&2
            exit "${STUB_LIST_RC}"
        fi
        if [ -n "${STUB_DATABASES:-}" ]; then printf "%s\n" "${STUB_DATABASES}"; fi
        ;;
    *USER_PRIVILEGES*)
        if [ -n "${STUB_PRIV_RC:-}" ]; then echo "ERROR 1142 denied" >&2; exit "${STUB_PRIV_RC}"; fi
        printf "%s\n" "${STUB_PRIVILEGES-$(printf "USAGE\nSELECT\nRELOAD\nSHOW VIEW\nEVENT\nTRIGGER")}"
        ;;
    *information_schema.TABLES*)
        if [ -n "${STUB_NONTX_RC:-}" ]; then echo "ERROR 1142 denied" >&2; exit "${STUB_NONTX_RC}"; fi
        if [ -n "${STUB_NONTX:-}" ]; then printf "%s\n" "${STUB_NONTX}"; fi
        ;;
esac
exit 0'
}

write_dump_stub() {
    write_stub "$1" "${STUB_RECORD}"'
db=""; skip=0; dd=0
for a in "$@"; do
    if [ "${skip}" = 1 ]; then skip=0; continue; fi
    if [ "${dd}" = 1 ]; then db="$a"; break; fi
    case "$a" in
        --) dd=1 ;;
        -u) skip=1 ;;
        -*) ;;
        *) db="$a"; break ;;
    esac
done
printf "%s\n" "${db}" >> "${STUB_DIR}/dumped.log"
in_list() { printf "%s\n" "$2" | grep -qxF -- "$1"; }
printf -- "-- MariaDB dump 10.19  Distrib 10.11.19-MariaDB\n"
printf "CREATE TABLE \`t\` (\`i\` int);\n"
if in_list "${db}" "${STUB_DUMP_FAIL:-}"; then
    echo "mariadb-dump: Couldn'"'"'t execute '"'"'show events'"'"': Access denied (1044)" >&2
    exit 2
fi
if in_list "${db}" "${STUB_DUMP_NOTRAILER:-}"; then
    exit 0
fi
printf -- "-- Dump completed on 2026-12-06  4:00:00\n"
exit 0'
}

# write_config [EXTRA LINES]: a valid test configuration (mode 0600) plus extra lines.
write_config() {
    cat > "${CONFIG}" <<EOF
MARIADB_DUMP_USER="mysql-backup"
MARIADB_DUMP_PASS="S3cr3tTok"
MARIADB_DUMP_DIR="${DUMP_DIR}"
MARIADB_DUMP_SKIP_DB="information_schema performance_schema sys"
MARIADB_DUMP_KEEP_DAYS=3
EOF
    if [[ $# -gt 0 ]]
    then
        printf '%s\n' "$@" >> "${CONFIG}"
    fi
    chmod 0600 "${CONFIG}"
}

# run_script: run the script under test with the stubs, under umask 022 as cron would.
run_script() {
    run run_script_inner
}

run_script_inner() {
    umask 022
    env PATH="${STUB_BIN}:${SYS_BIN}" TMPDIR="${TEST_TMP}" \
        MARIADB_DUMP_CONFIGURATION="${CONFIG}" \
        OZO_MARIADB_BACKUP_LOCKFILE="${LOCK_FILE}" \
        "$(command -v bash)" "${SCRIPT}"
}

# Messages logged at a priority, one per line.
logged() {
    if [[ -f "${STUB_DIR}/logger.log" ]]
    then
        grep -F "local0.$1"$'\t' "${STUB_DIR}/logger.log" | cut -f2-
    fi
}

# The arguments of the dump calls.
dump_calls() {
    grep -E '^(mariadb-dump|mysqldump) ' "${STUB_DIR}/calls.log"
}
