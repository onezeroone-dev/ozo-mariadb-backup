#!/bin/bash
# Script Name: ozo-mariadb-backup.sh
# Version    : 1.1.0
# Description: Creates a dump of all MariaDB databases and performs history maintenance.
# Usage      : /usr/sbin/ozo-mariadb-backup.sh
# Author     : Andy Lievertz <alievertz@onezeroone.dev>
# Link       : https://github.com/onezeroone-dev/ozo-mariadb-backup/blob/main/README.md
# Exit codes : 0 success; 1 any failure.
# Copyright  : Copyright (C) 2023-2026 Andy Lievertz
# License    : GNU General Public License, version 2 only (GPL-2.0-only). This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file or https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
# SPDX-License-Identifier: GPL-2.0-only

# FUNCTIONS
function ozo-log {
    # Function   : ozo-log
    # Description: Logs output to the system log
    # Arguments  :
    #   LEVEL    : The log level. Allowed values are "err", "info", or "warning". Defaults to "info".
    #   MESSAGE  : The message to log.

    # Determine if MESSAGE is not null
    if [[ -n "${MESSAGE:-}" ]]
    then
        # Message is not null; log the MESSAGE with LEVEL (default "info")
        logger -p "local0.${LEVEL:-info}" -t "OZO MariaDB Backup" -- "${MESSAGE}"
    fi
}

function ozo-log-file {
    # Function   : ozo-log-file
    # Description: Logs the first lines of a file (such as a client's standard error) to the system log.
    # Arguments  :
    #   $1       : The log level.
    #   $2       : A prefix for each line, such as the program that wrote the file.
    #   $3       : The file to log. Nothing is logged if it is missing or empty.

    local level="$1" prefix="$2" file="$3" line count=0
    # Determine if the file is missing or empty
    if [[ ! -s "${file}" ]]
    then
        return 0
    fi
    # Log each line, up to 20
    while IFS= read -r line || [[ -n "${line}" ]]
    do
        count=$((count + 1))
        if (( count > 20 ))
        then
            LEVEL="${level}" MESSAGE="${prefix}: (further lines omitted)" ozo-log
            break
        fi
        LEVEL="${level}" MESSAGE="${prefix}: ${line}" ozo-log
    done < "${file}"
    return 0
}

function ozo-option-value {
    # Function   : ozo-option-value
    # Description: Prints a value quoted and escaped for a MariaDB option file: wrapped in double quotes,
    #              with "\" written as "\\" and '"' written as '\"'.
    # Arguments  :
    #   $1       : The value.

    local bs="\\" value="$1"
    value="${value//"${bs}"/"${bs}${bs}"}"
    value="${value//\"/"${bs}\""}"
    printf '"%s"' "${value}"
}

function ozo-glob-escape {
    # Function   : ozo-glob-escape
    # Description: Prints a string with the glob characters "\", "*", "?" and "[" escaped, so find -name matches it literally.
    # Arguments  :
    #   $1       : The string.

    local bs="\\" value="$1"
    value="${value//"${bs}"/"${bs}${bs}"}"
    value="${value//\*/"${bs}*"}"
    value="${value//\?/"${bs}?"}"
    value="${value//\[/"${bs}["}"
    printf '%s' "${value}"
}

function ozo-file-mode {
    # Function   : ozo-file-mode
    # Description: Prints the owner's numeric user ID and the octal permission bits of a file, for example "0 600".
    # Arguments  :
    #   $1       : The file.

    stat -L -c '%u %a' -- "$1"
}

function ozo-mariadb-dump-check-config-file {
    # Function   : ozo-mariadb-dump-check-config-file
    # Description: Checks the owner and mode of the configuration file before it is sourced. Returns 1 (FALSE) if
    #              it is not owned by the user running the script (root in production) or if other users can write
    #              to it; logs a warning if other users can read it (it holds the database password).

    local owner mode
    if ! read -r owner mode < <(ozo-file-mode "${MARIADB_DUMP_CONFIGURATION}")
    then
        LEVEL="err" MESSAGE="Could not read the owner and mode of ${MARIADB_DUMP_CONFIGURATION}." ozo-log
        return 1
    fi
    # Determine if the file is owned by someone else
    if [[ "${owner}" != "${EUID}" ]]
    then
        LEVEL="err" MESSAGE="Configuration file ${MARIADB_DUMP_CONFIGURATION} is not owned by user ID ${EUID}; refusing to read it." ozo-log
        return 1
    fi
    # Determine if group or others can write to the file
    if (( (8#${mode}) & 8#022 ))
    then
        LEVEL="err" MESSAGE="Configuration file ${MARIADB_DUMP_CONFIGURATION} is writable by other users (mode ${mode}); refusing to read it. Run: chmod 0600 ${MARIADB_DUMP_CONFIGURATION}" ozo-log
        return 1
    fi
    # Determine if group or others can read the file
    if (( (8#${mode}) & 8#044 ))
    then
        LEVEL="warning" MESSAGE="Configuration file ${MARIADB_DUMP_CONFIGURATION} is readable by other users (mode ${mode}) and may hold the database password. Run: chmod 0600 ${MARIADB_DUMP_CONFIGURATION}" ozo-log
    fi
    return 0
}

function ozo-mariadb-dump-create-output-dir {
    # Function   : ozo-mariadb-dump-create-output-dir
    # Description: Checks for the existence of the output directory and creates it (mode 0700) if missing, and
    #              makes existing dump files readable by root only. Returns 0 (TRUE) if the directory exists or is
    #              created successfully and 1 (FALSE) if the directory does not exist and cannot be created.

    local owner mode
    # Determine if the dump directory does not exist
    if [[ ! -d "${MARIADB_DUMP_DIR}" ]]
    then
        # Directory does not exist; attempt to create it (umask 077 makes it 0700)
        if ! mkdir -p -- "${MARIADB_DUMP_DIR}"
        then
            return 1
        fi
    fi
    # Determine if the directory is open to other users; the dump files are private either way
    if read -r owner mode < <(ozo-file-mode "${MARIADB_DUMP_DIR}") && (( (8#${mode}) & 8#077 ))
    then
        LEVEL="warning" MESSAGE="Dump directory ${MARIADB_DUMP_DIR} is accessible to other users (mode ${mode}); dump files are kept private, but consider: chmod 0700 ${MARIADB_DUMP_DIR}" ozo-log
    fi
    # Determine if any existing dump files (from older versions) can be read by other users
    if [[ -n "$(find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f -name '*-mysqldump.sql*' -perm /077 -print -quit)" ]]
    then
        # Make them private
        if find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f -name '*-mysqldump.sql*' -perm /077 -exec chmod go-rwx -- {} +
        then
            LEVEL="warning" MESSAGE="Removed group and other permissions from existing dump files in ${MARIADB_DUMP_DIR}." ozo-log
        else
            LEVEL="err" MESSAGE="Could not remove group and other permissions from existing dump files in ${MARIADB_DUMP_DIR}." ozo-log
            return 1
        fi
    fi
    return 0
}

function ozo-mariadb-dump-validate-configuration {
    # Function   : ozo-mariadb-dump-validate-configuration
    # Description: Performs a series of checks against the script configuration. Returns 0 (TRUE) if all checks pass and 1 (FALSE) if any check fails.

    # Control variable
    local RETURN=0 USERDEFVAR BINARY SERVICE owner mode
    # Determine if the configuration file exists
    if [[ -f "${MARIADB_DUMP_CONFIGURATION}" ]]
    then
        # Configuration file exists; determine if it is safe to source
        if ! ozo-mariadb-dump-check-config-file
        then
            return 1
        fi
        # Source it
        # shellcheck source=ozo-mariadb-backup.conf
        source "${MARIADB_DUMP_CONFIGURATION}"
        # Determine the authentication mode
        if [[ -n "${MARIADB_DUMP_OPTION_FILE:-}" ]]
        then
            # Operator-managed option file
            if [[ -n "${MARIADB_DUMP_AUTH:-}" && "${MARIADB_DUMP_AUTH}" != "password" ]]
            then
                LEVEL="err" MESSAGE="Set either MARIADB_DUMP_OPTION_FILE or MARIADB_DUMP_AUTH=\"${MARIADB_DUMP_AUTH}\", not both." ozo-log
                RETURN=1
            fi
            AUTH_MODE="option-file"
            if [[ ! -f "${MARIADB_DUMP_OPTION_FILE}" ]]
            then
                LEVEL="err" MESSAGE="MARIADB_DUMP_OPTION_FILE ${MARIADB_DUMP_OPTION_FILE} does not exist." ozo-log
                RETURN=1
            elif ! read -r owner mode < <(ozo-file-mode "${MARIADB_DUMP_OPTION_FILE}") || [[ "${owner}" != "${EUID}" ]] || (( (8#${mode}) & 8#077 ))
            then
                LEVEL="err" MESSAGE="MARIADB_DUMP_OPTION_FILE ${MARIADB_DUMP_OPTION_FILE} must be owned by user ID ${EUID} with mode 0600 or stricter; refusing to use it." ozo-log
                RETURN=1
            fi
        else
            case "${MARIADB_DUMP_AUTH:-password}" in
                password)
                    # User name and password from the configuration file (the default)
                    AUTH_MODE="password"
                    for USERDEFVAR in MARIADB_DUMP_USER MARIADB_DUMP_PASS
                    do
                        if [[ -z "${!USERDEFVAR:-}" ]]
                        then
                            LEVEL="err" MESSAGE="User-defined variable ${USERDEFVAR} is not set." ozo-log
                            RETURN=1
                        fi
                    done
                    if [[ "${MARIADB_DUMP_USER:-}${MARIADB_DUMP_PASS:-}" == *$'\n'* ]]
                    then
                        LEVEL="err" MESSAGE="MARIADB_DUMP_USER and MARIADB_DUMP_PASS must not contain a line break." ozo-log
                        RETURN=1
                    fi
                    ;;
                socket)
                    # Database user root over the Unix socket; no stored password
                    AUTH_MODE="socket"
                    ;;
                *)
                    LEVEL="err" MESSAGE="MARIADB_DUMP_AUTH must be \"password\" or \"socket\", not \"${MARIADB_DUMP_AUTH}\"." ozo-log
                    RETURN=1
                    ;;
            esac
        fi
        # Determine if the dump directory is set
        if [[ -z "${MARIADB_DUMP_DIR:-}" ]]
        then
            LEVEL="err" MESSAGE="User-defined variable MARIADB_DUMP_DIR is not set." ozo-log
            RETURN=1
        fi
        # Determine if the retention period is a whole number of days; if not, dumps still run but nothing is deleted
        if [[ ! "${MARIADB_DUMP_KEEP_DAYS:-}" =~ ^[0-9]+$ ]]
        then
            LEVEL="err" MESSAGE="MARIADB_DUMP_KEEP_DAYS must be a whole number of days, not \"${MARIADB_DUMP_KEEP_DAYS:-}\"; old dumps will not be deleted." ozo-log
            KEEP_DAYS_VALID=0
        fi
        # Choose the client programs: the MariaDB names, or the MySQL names
        if command -v mariadb > /dev/null 2>&1 && command -v mariadb-dump > /dev/null 2>&1
        then
            CLIENT_BIN="mariadb"
            DUMP_BIN="mariadb-dump"
        elif command -v mysql > /dev/null 2>&1 && command -v mysqldump > /dev/null 2>&1
        then
            CLIENT_BIN="mysql"
            DUMP_BIN="mysqldump"
        else
            LEVEL="err" MESSAGE="Missing mariadb and mariadb-dump (or mysql and mysqldump) binaries." ozo-log
            RETURN=1
        fi
        # Iterate through other required binaries
        for BINARY in bzip2 chmod date find grep mkdir mv rm stat systemctl tail
        do
            # Determine if binary does not exist
            if ! command -v "${BINARY}" > /dev/null 2>&1
            then
                # Binary does not exist
                LEVEL="err" MESSAGE="Missing ${BINARY} binary." ozo-log
                RETURN=1
            fi
        done
        # Determine if the database service is started (MariaDB, or MySQL)
        SERVICE=""
        for SERVICE in mariadb mysqld mysql ""
        do
            if [[ -n "${SERVICE}" ]] && systemctl is-active --quiet "${SERVICE}"
            then
                break
            fi
        done
        if [[ -z "${SERVICE}" ]]
        then
            # Service is not started
            LEVEL="err" MESSAGE="MariaDB service is not running." ozo-log
            RETURN=1
        fi
    else
        # Configuration file does not exist
        LEVEL="err" MESSAGE="Missing configuration file ${MARIADB_DUMP_CONFIGURATION}" ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-mariadb-dump-write-option-file {
    # Function   : ozo-mariadb-dump-write-option-file
    # Description: Sets OPTION_FILE, the option file passed to the client programs with --defaults-file. In
    #              "password" and "socket" modes it writes a private temporary file, so the password is never on a
    #              command line, and copies the socket, host, port and protocol from the system's client option
    #              files (--defaults-file skips them). Returns 1 (FALSE) if the file cannot be written.

    local line
    # Determine if the operator supplied an option file
    if [[ "${AUTH_MODE}" == "option-file" ]]
    then
        OPTION_FILE="${MARIADB_DUMP_OPTION_FILE}"
        return 0
    fi
    OPTION_FILE="${WORK_DIR}/client.cnf"
    {
        printf '[client]\n'
        if [[ "${AUTH_MODE}" == "socket" ]]
        then
            printf 'user=root\n'
        else
            printf 'user=%s\n' "$(ozo-option-value "${MARIADB_DUMP_USER}")"
            printf 'password=%s\n' "$(ozo-option-value "${MARIADB_DUMP_PASS}")"
        fi
        # Copy connection settings (not credentials) from the system's client option files
        if command -v my_print_defaults > /dev/null 2>&1
        then
            while IFS= read -r line
            do
                case "${line}" in
                    --socket=*|--host=*|--port=*|--protocol=*)
                        line="${line#--}"
                        printf '%s=%s\n' "${line%%=*}" "$(ozo-option-value "${line#*=}")"
                        ;;
                esac
            done < <(my_print_defaults client client-server client-mariadb 2> /dev/null)
        fi
    } > "${OPTION_FILE}" || {
        LEVEL="err" MESSAGE="Could not write the temporary option file ${OPTION_FILE}." ozo-log
        return 1
    }
    return 0
}

function ozo-mariadb-dump-preflight {
    # Function   : ozo-mariadb-dump-preflight
    # Description: Checks the account's global privileges, logs a warning naming any that are missing, and sets
    #              DUMP_OPTS (events are dumped only if the account has EVENT; without it every dump would fail).
    #              Missing privileges never stop the run.

    local privileges privilege list missing=() user_query
    DUMP_OPTS=(
        --single-transaction
        --routines
        --triggers
        --default-character-set=utf8mb4
        --no-tablespaces
        --flush-logs
        --ignore-table=mysql.event
    )
    user_query="SELECT PRIVILEGE_TYPE FROM information_schema.USER_PRIVILEGES WHERE GRANTEE = CONCAT(QUOTE(SUBSTRING_INDEX(CURRENT_USER(), '@', 1)), '@', QUOTE(SUBSTRING_INDEX(CURRENT_USER(), '@', -1)))"
    if ! privileges="$("${CLIENT_BIN}" "--defaults-file=${OPTION_FILE}" -N -B -r -e "${user_query}" 2> "${ERRFILE}")"
    then
        LEVEL="warning" MESSAGE="Could not check the account's privileges; events will not be dumped." ozo-log
        ozo-log-file warning "${CLIENT_BIN}" "${ERRFILE}"
        return 0
    fi
    for privilege in SELECT "SHOW VIEW" TRIGGER EVENT RELOAD
    do
        if ! grep -qxF -- "${privilege}" <<< "${privileges}"
        then
            missing+=("${privilege}")
        fi
    done
    if (( ${#missing[@]} > 0 ))
    then
        list="${missing[0]}"
        for privilege in "${missing[@]:1}"
        do
            list="${list}, ${privilege}"
        done
        LEVEL="warning" MESSAGE="The backup account lacks global privileges: ${list}. Without TRIGGER, triggers are left out of the dumps; without EVENT, events are. Grant them with: GRANT ${list} ON *.* TO the backup account (see the README)." ozo-log
    fi
    if grep -qxF -- "EVENT" <<< "${privileges}"
    then
        DUMP_OPTS+=(--events)
    fi
    return 0
}

function ozo-mariadb-dump-find-nontransactional {
    # Function   : ozo-mariadb-dump-find-nontransactional
    # Description: Fills NONTRANSACTIONAL (database name to a list of tables) with tables that are not InnoDB, which
    #              --single-transaction does not keep consistent. Failure only means no warnings.

    local schema tables
    NONTRANSACTIONAL=()
    while IFS=$'\t' read -r schema tables
    do
        if [[ -n "${schema}" ]]
        then
            NONTRANSACTIONAL["${schema}"]="${tables}"
        fi
    done < <("${CLIENT_BIN}" "--defaults-file=${OPTION_FILE}" -N -B -r -e "SELECT TABLE_SCHEMA, GROUP_CONCAT(CONCAT(TABLE_NAME, ' (', ENGINE, ')') ORDER BY TABLE_NAME SEPARATOR ', ') FROM information_schema.TABLES WHERE TABLE_TYPE = 'BASE TABLE' AND ENGINE <> 'InnoDB' AND TABLE_SCHEMA NOT IN ('mysql', 'information_schema', 'performance_schema', 'sys') GROUP BY TABLE_SCHEMA" 2> /dev/null)
    return 0
}

function ozo-mariadb-dump-is-skipped {
    # Function   : ozo-mariadb-dump-is-skipped
    # Description: Returns 0 (TRUE) if the database name is one of the space-separated names in MARIADB_DUMP_SKIP_DB
    #              (whole names only) and 1 (FALSE) if it is not.
    # Arguments  :
    #   $1       : The database name.

    local name="$1" skip
    local -a skips=()
    read -r -a skips <<< "${MARIADB_DUMP_SKIP_DB:-}"
    for skip in "${skips[@]}"
    do
        if [[ "${skip}" == "${name}" ]]
        then
            return 0
        fi
    done
    return 1
}

function ozo-mariadb-dump-is-complete {
    # Function   : ozo-mariadb-dump-is-complete
    # Description: Returns 0 (TRUE) if a compressed dump decompresses end to end and its last line is the
    #              "-- Dump completed" trailer, and 1 (FALSE) if not.
    # Arguments  :
    #   $1       : The compressed dump file.

    bzip2 -dc -- "$1" | tail -n 1 | grep -q '^-- Dump completed'
}

function ozo-mariadb-dump-retention {
    # Function   : ozo-mariadb-dump-retention
    # Description: Deletes this database's dump files older than MARIADB_DUMP_KEEP_DAYS days. Matches only this
    #              database's own file names (timestamp, exact name, suffix). Returns 1 (FALSE) if find fails.
    # Arguments  :
    #   $1       : The database name.

    local ts='[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]' name
    name="$(ozo-glob-escape "$1")"
    find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f \
        \( -name "${ts}-${name}-mysqldump.sql.bz2" \
        -o -name "${ts}-${name}-mysqldump.sql.bz2.partial" \
        -o -name "${ts}-${name}-mysqldump.sql" \) \
        -mtime +"${MARIADB_DUMP_KEEP_DAYS}" -delete
}

function ozo-mariadb-dump-database {
    # Function   : ozo-mariadb-dump-database
    # Description: Dumps one database through bzip2 to a temporary ".partial" name, checks the dump is complete,
    #              renames it to its final name and runs retention for that database. On failure, removes the
    #              partial file, logs the client's errors and leaves older dumps alone. Returns 0 (TRUE) on success
    #              and 1 (FALSE) on failure.
    # Arguments  :
    #   $1       : The database name.

    local database="$1" final
    final="${MARIADB_DUMP_DIR}/$(date +%Y%m%d-%H%M%S)-${database}-mysqldump.sql.bz2"
    CURRENT_PARTIAL="${final}.partial"
    # Determine if the dump and its compression succeeded
    if "${DUMP_BIN}" "--defaults-file=${OPTION_FILE}" "${DUMP_OPTS[@]}" -- "${database}" 2> "${ERRFILE}" | bzip2 -c > "${CURRENT_PARTIAL}"
    then
        # Determine if the dump is complete and could be renamed to its final name
        if ozo-mariadb-dump-is-complete "${CURRENT_PARTIAL}" && mv -f -- "${CURRENT_PARTIAL}" "${final}"
        then
            CURRENT_PARTIAL=""
            ozo-log-file warning "${DUMP_BIN} (${database})" "${ERRFILE}"
            # Determine if the retention period is valid; remove dump files older than the configured number of days
            if (( KEEP_DAYS_VALID )) && ! ozo-mariadb-dump-retention "${database}"
            then
                LEVEL="err" MESSAGE="Error removing old dumps of ${database}." ozo-log
                return 1
            fi
            # Log
            LEVEL="info" MESSAGE="Successfully dumped database ${database}." ozo-log
            return 0
        fi
        LEVEL="err" MESSAGE="Dump of ${database} is incomplete (no \"-- Dump completed\" trailer) or could not be renamed; removed it." ozo-log
    fi
    # Failure; remove the partial file and log
    rm -f -- "${CURRENT_PARTIAL}"
    CURRENT_PARTIAL=""
    LEVEL="err" MESSAGE="Error dumping ${database}" ozo-log
    ozo-log-file err "${DUMP_BIN} (${database})" "${ERRFILE}"
    return 1
}

function ozo-mariadb-dump-databases {
    # Function   : ozo-mariadb-dump-databases
    # Description: Generates a list of databases and performs a dump of each, skipping databases in MARIADB_DUMP_SKIP_DB. Returns 0 (TRUE) if all databases dump and 1 (FALSE) if any one job fails.

    # Control variable
    local RETURN=0 DATABASES DATABASE
    # Obtain list of databases, one per line
    if ! DATABASES="$("${CLIENT_BIN}" "--defaults-file=${OPTION_FILE}" -N -B -r -e 'SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME' 2> "${ERRFILE}")"
    then
        LEVEL="err" MESSAGE="Could not list databases; check the credentials and the server." ozo-log
        ozo-log-file err "${CLIENT_BIN}" "${ERRFILE}"
        return 1
    fi
    # Determine that DATABASES is not null
    if [[ -n "${DATABASES}" ]]
    then
        ozo-mariadb-dump-preflight
        ozo-mariadb-dump-find-nontransactional
        # DATABASES is not null; iterate through the databases
        while IFS= read -r DATABASE
        do
            # Determine if database is found in MARIADB_DUMP_SKIP_DB
            if ozo-mariadb-dump-is-skipped "${DATABASE}"
            then
                # Database is found in MARIADB_DUMP_SKIP_DB; skip it
                LEVEL="warning" MESSAGE="Database ${DATABASE} found in MARIADB_DUMP_SKIP_DB; skipping." ozo-log
            elif [[ -z "${DATABASE}" || "${DATABASE}" == */* || "${DATABASE}" == *[[:cntrl:]]* ]]
            then
                # The name can't be used safely in a file name
                LEVEL="err" MESSAGE="Database name \"${DATABASE//[[:cntrl:]]/?}\" contains a slash or a control character and cannot be dumped to a file; add it to MARIADB_DUMP_SKIP_DB to skip it." ozo-log
                RETURN=1
            else
                # Warn about tables --single-transaction can't keep consistent
                if [[ -n "${NONTRANSACTIONAL[${DATABASE}]:-}" ]]
                then
                    LEVEL="warning" MESSAGE="Database ${DATABASE} has tables that are not InnoDB and may be inconsistent in the dump: ${NONTRANSACTIONAL[${DATABASE}]}" ozo-log
                fi
                # Dump it
                if ! ozo-mariadb-dump-database "${DATABASE}"
                then
                    RETURN=1
                fi
            fi
        done <<< "${DATABASES}"
    else
        # No databases found
        LEVEL="warning" MESSAGE="No databases found." ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-mariadb-dump-program-loop {
    # Function   : ozo-mariadb-dump-program-loop
    # Description: Validates configuration, creates output dir, dumps databases, performs maintenance. Returns 0 (TRUE) if all methods succeed and 1 (FALSE) if any method fails.

    # Control variable
    local RETURN=0
    # Determine if configuration validates
    if ozo-mariadb-dump-validate-configuration
    then
        # Configuration validates; determine if output directory exists or has been created
        if ozo-mariadb-dump-create-output-dir
        then
            # Output directory exists or has been created; determine if the option file is written and database dumping does not succeed
            if ! ozo-mariadb-dump-write-option-file || ! ozo-mariadb-dump-databases
            then
                # Databases failed to dump
                LEVEL="err" MESSAGE="Error dumping databases" ozo-log
                RETURN=1
            fi
        else
            # Output directory does not exist and could not be created
            LEVEL="err" MESSAGE="Output directory not found and could not be created" ozo-log
            RETURN=1
        fi
        # An invalid retention period fails the run even when the dumps succeed
        if (( ! KEEP_DAYS_VALID ))
        then
            RETURN=1
        fi
    else
        # Configuration failed to validate
        LEVEL="err" MESSAGE="Configuration did not validate" ozo-log
        RETURN=1
    fi
    return ${RETURN}
}

function ozo-mariadb-dump-cleanup {
    # Function   : ozo-mariadb-dump-cleanup
    # Description: Runs on exit: removes a partial dump left by an interrupted run and the private work directory
    #              (which holds the temporary option file), and logs an unexpected stop.

    local status=$?
    if [[ -n "${CURRENT_PARTIAL:-}" ]]
    then
        rm -f -- "${CURRENT_PARTIAL}"
    fi
    if [[ -n "${WORK_DIR:-}" ]]
    then
        rm -rf -- "${WORK_DIR}"
    fi
    if (( ! FINISHED ))
    then
        LEVEL="err" MESSAGE="OZO MariaDB Backup stopped unexpectedly (exit status ${status})." ozo-log
        exit 1
    fi
}

function main {
    # Function   : main
    # Description: Runs the backup and exits 0 on success or 1 on any failure.

    set -euo pipefail
    # Files and directories created from here on are readable by root only
    umask 077
    # Control variables
    EXIT=0
    FINISHED=0
    KEEP_DAYS_VALID=1
    CURRENT_PARTIAL=""
    WORK_DIR=""
    declare -gA NONTRANSACTIONAL=()
    trap ozo-mariadb-dump-cleanup EXIT
    trap 'exit 1' INT TERM HUP
    # Log a process start message
    LEVEL="info" MESSAGE="OZO MariaDB Backup process starting." ozo-log
    # Create a private work directory for the temporary option file and the clients' error output
    if ! WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ozo-mariadb-backup.XXXXXXXXXX")"
    then
        WORK_DIR=""
        LEVEL="err" MESSAGE="Could not create a temporary directory." ozo-log
        EXIT=1
    else
        ERRFILE="${WORK_DIR}/client.err"
        # Determine if ozo-mariadb-backup succeeded; unexpected output is logged rather than mailed by cron
        if ozo-mariadb-dump-program-loop > /dev/null 2> "${WORK_DIR}/script.err"
        then
            # Success
            LEVEL="info" MESSAGE="Finished MariaDB Backup with success." ozo-log
        else
            # Failure
            LEVEL="err" MESSAGE="Finished MariaDB Backup with errors." ozo-log
            EXIT=1
        fi
        ozo-log-file warning "ozo-mariadb-backup.sh" "${WORK_DIR}/script.err"
    fi
    # Log a process complete message
    LEVEL="info" MESSAGE="OZO MariaDB Backup process complete." ozo-log
    FINISHED=1
    # Exit
    exit "${EXIT}"
}

# MAIN
# The configuration file; the environment may override it (for tests), and the default is unchanged
MARIADB_DUMP_CONFIGURATION="${MARIADB_DUMP_CONFIGURATION:-/etc/ozo-mariadb-backup.conf}"
# Run main unless the file is being sourced (by the tests)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]
then
    main "$@"
fi
