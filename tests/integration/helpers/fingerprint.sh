#!/bin/bash
# fingerprint.sh DB: print a stable text fingerprint of one database, so two
# can be compared with diff (DeBrA's restore-test design,
# agents-documentation/REVIEW-2026-12-06-DATABASE.md).
#
# Covers, per base table: row count, CHECKSUM TABLE ... EXTENDED and SHOW
# CREATE TABLE; then routines and their parameters, triggers, views, events
# and foreign keys. The database's own name is replaced with @DB@, so a
# database restored under another name compares equal.
#
# Runs as root over the Unix socket. Test databases only: the name is put
# into SQL as a literal and must not contain quotes or backticks.
set -euo pipefail

if [[ $# -ne 1 || "$1" == *[\'\`\\]* ]]
then
    echo "usage: $0 DB (no quotes or backticks in the name)" >&2
    exit 1
fi
db="$1"

q() {
    mariadb --default-character-set=utf8mb4 -N -B -r -e "$1"
}

# Replace the database name (as `db`. or 'db') with @DB@.
anonymise() {
    local line
    while IFS= read -r line
    do
        line="${line//\`${db}\`/\`@DB@\`}"
        line="${line//\'${db}\'/\'@DB@\'}"
        printf '%s\n' "${line}"
    done
}

{
    echo "## tables"
    while IFS= read -r table
    do
        echo "# table ${table}"
        q "SELECT COUNT(*) FROM \`${db}\`.\`${table}\`"
        q "CHECKSUM TABLE \`${db}\`.\`${table}\` EXTENDED" | cut -f2
        q "SHOW CREATE TABLE \`${db}\`.\`${table}\`" | cut -f2-
    done < <(q "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = '${db}' AND TABLE_TYPE = 'BASE TABLE' ORDER BY TABLE_NAME")

    echo "## routines"
    q "SELECT ROUTINE_TYPE, ROUTINE_NAME, DTD_IDENTIFIER, ROUTINE_DEFINITION, IS_DETERMINISTIC, SQL_DATA_ACCESS, SECURITY_TYPE, SQL_MODE, DEFINER, CHARACTER_SET_CLIENT, COLLATION_CONNECTION FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = '${db}' ORDER BY ROUTINE_TYPE, ROUTINE_NAME"
    echo "## parameters"
    q "SELECT SPECIFIC_NAME, ORDINAL_POSITION, PARAMETER_MODE, PARAMETER_NAME, DTD_IDENTIFIER FROM information_schema.PARAMETERS WHERE SPECIFIC_SCHEMA = '${db}' ORDER BY SPECIFIC_NAME, ORDINAL_POSITION"
    echo "## triggers"
    q "SELECT TRIGGER_NAME, EVENT_MANIPULATION, EVENT_OBJECT_TABLE, ACTION_ORDER, ACTION_TIMING, ACTION_STATEMENT, SQL_MODE, DEFINER FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = '${db}' ORDER BY TRIGGER_NAME"
    echo "## views"
    q "SELECT TABLE_NAME, VIEW_DEFINITION, CHECK_OPTION, SECURITY_TYPE, DEFINER FROM information_schema.VIEWS WHERE TABLE_SCHEMA = '${db}' ORDER BY TABLE_NAME"
    echo "## events"
    q "SELECT EVENT_NAME, EVENT_DEFINITION, EVENT_TYPE, INTERVAL_VALUE, INTERVAL_FIELD, STATUS, ON_COMPLETION, SQL_MODE, DEFINER FROM information_schema.EVENTS WHERE EVENT_SCHEMA = '${db}' ORDER BY EVENT_NAME"
    echo "## foreign keys"
    q "SELECT CONSTRAINT_NAME, TABLE_NAME, REFERENCED_TABLE_NAME, UPDATE_RULE, DELETE_RULE FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE CONSTRAINT_SCHEMA = '${db}' ORDER BY CONSTRAINT_NAME"
} | anonymise
