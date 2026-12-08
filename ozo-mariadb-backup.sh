#!/bin/bash
# Script Name: ozo-mariadb-backup.sh
# Version    : 2.0.0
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
    # Description: Logs output to the system log.
    # Arguments  :
    #   LEVEL    : The log level. Allowed values are "err", "info", or "warning". Defaults to "info".
    #   MESSAGE  : The message to log.

    # Determine if MESSAGE is not null
    if [[ -n "${MESSAGE:-}" ]]
    then
        # Message is not null; log the MESSAGE with LEVEL (default "info")
        logger -p "local0.${LEVEL:-info}" -t "ozo-mariadb-backup" -- "${MESSAGE}"
    fi
}

function ozo-log-file {
    # Function   : ozo-log-file
    # Description: Logs the first lines of a file (such as a client's standard error) to the system log.
    # Arguments  :
    #   $1       : The log level.
    #   $2       : A prefix for each line, such as the program that wrote the file.
    #   $3       : The file to log. Nothing is logged if it is missing or empty.

    # Control variables
    local level="$1" prefix="$2" file="$3" line count=0
    # Determine if the file is missing or empty
    if [[ ! -s "${file}" ]]
    then
        # File is missing or empty; return
        return 0
    fi
    # Iterate over the lines of the file, logging up to 20
    while IFS= read -r line || [[ -n "${line}" ]]
    do
        # Count the line
        count=$((count + 1))
        # Determine if more than 20 lines have been read
        if (( count > 20 ))
        then
            # Too many lines; log that the rest are omitted and stop
            LEVEL="${level}" MESSAGE="${prefix}: (further lines omitted)" ozo-log
            break
        fi
        # Log the line
        LEVEL="${level}" MESSAGE="${prefix}: ${line}" ozo-log
    done < "${file}"
    # Return
    return 0
}

function ozo-option-value {
    # Function   : ozo-option-value
    # Description: Prints a value quoted and escaped for a MariaDB option file: wrapped in double quotes, with "\" written as "\\" and '"' written as '\"'.
    # Arguments  :
    #   $1       : The value.

    # Control variables
    local bs="\\" value="$1"
    # Double each backslash
    value="${value//"${bs}"/"${bs}${bs}"}"
    # Escape each double quote
    value="${value//\"/"${bs}\""}"
    # Print the value in double quotes
    printf '"%s"' "${value}"
}

function ozo-glob-escape {
    # Function   : ozo-glob-escape
    # Description: Prints a string with the glob characters "\", "*", "?" and "[" escaped, so find -name matches it literally.
    # Arguments  :
    #   $1       : The string.

    # Control variables
    local bs="\\" value="$1"
    # Escape backslashes first, then "*", "?" and "["
    value="${value//"${bs}"/"${bs}${bs}"}"
    value="${value//\*/"${bs}*"}"
    value="${value//\?/"${bs}?"}"
    value="${value//\[/"${bs}["}"
    # Print the escaped value
    printf '%s' "${value}"
}

function ozo-file-mode {
    # Function   : ozo-file-mode
    # Description: Prints the owner's numeric user ID and the octal permission bits of a file, for example "0 600".
    # Arguments  :
    #   $1       : The file.

    # Print the owner's user ID and the mode
    stat -L -c '%u %a' -- "$1"
}

function ozo-mariadb-dump-check-config-file {
    # Function   : ozo-mariadb-dump-check-config-file
    # Description: Checks the owner and mode of the configuration file before it is sourced. Returns 1 (FALSE) if it is not owned by the user running the script (root in production) or if other users can write to it; logs a warning if other users can read it (it holds the database password).

    # Control variables
    local owner mode
    # Determine if the owner and mode can't be read
    if ! read -r owner mode < <(ozo-file-mode "${MARIADB_DUMP_CONFIGURATION}")
    then
        # Owner and mode can't be read; log and return
        LEVEL="err" MESSAGE="Could not read the owner and mode of ${MARIADB_DUMP_CONFIGURATION}." ozo-log
        return 1
    fi
    # Determine if the file is owned by someone else
    if [[ "${owner}" != "${EUID}" ]]
    then
        # File is owned by someone else; log and return
        LEVEL="err" MESSAGE="Configuration file ${MARIADB_DUMP_CONFIGURATION} is not owned by user ID ${EUID}; refusing to read it." ozo-log
        return 1
    fi
    # Determine if group or others can write to the file
    if (( (8#${mode}) & 8#022 ))
    then
        # File is writable by other users; log and return
        LEVEL="err" MESSAGE="Configuration file ${MARIADB_DUMP_CONFIGURATION} is writable by other users (mode ${mode}); refusing to read it. Run: chmod 0600 ${MARIADB_DUMP_CONFIGURATION}" ozo-log
        return 1
    fi
    # Determine if group or others can read the file
    if (( (8#${mode}) & 8#044 ))
    then
        # File is readable by other users; log a warning
        LEVEL="warning" MESSAGE="Configuration file ${MARIADB_DUMP_CONFIGURATION} is readable by other users (mode ${mode}) and may hold the database password. Run: chmod 0600 ${MARIADB_DUMP_CONFIGURATION}" ozo-log
    fi
    # Return
    return 0
}

function ozo-mariadb-dump-create-output-dir {
    # Function   : ozo-mariadb-dump-create-output-dir
    # Description: Checks for the existence of the output directory and creates it (mode 0700) if missing, makes an existing directory that other users can open mode 0700 unless it holds other files or has the sticky bit (it may be shared; then it logs a warning instead), and makes existing dump files readable by root only. Returns 0 (TRUE) if the directory exists or is created successfully and 1 (FALSE) if the directory does not exist and cannot be created.

    # Control variables
    local owner mode
    # Determine if the dump directory does not exist
    if [[ ! -d "${MARIADB_DUMP_DIR}" ]]
    then
        # Directory does not exist; determine if creating it fails (umask 077 makes it 0700)
        if ! mkdir -p -- "${MARIADB_DUMP_DIR}"
        then
            # Directory could not be created; return
            return 1
        fi
    fi
    # Determine if the directory is open to other users; the dump files are private either way
    if read -r owner mode < <(ozo-file-mode "${MARIADB_DUMP_DIR}") && (( (8#${mode}) & 8#077 ))
    then
        # Directory is open to other users; determine if it holds anything but dump files (and lost+found), or has the sticky bit, so that it may be shared
        if (( (8#${mode}) & 8#1000 )) || [[ -n "$(find "${MARIADB_DUMP_DIR}/" -mindepth 1 -maxdepth 1 ! \( -type f -name '*-mysqldump.sql*' \) ! -name 'lost+found' -print -quit)" ]]
        then
            # Directory may be shared; log a warning and leave it alone
            LEVEL="warning" MESSAGE="Dump directory ${MARIADB_DUMP_DIR} is accessible to other users (mode ${mode}) and holds other files, so it was not changed; dump files are kept private. If it is only for dumps, run: chmod 0700 ${MARIADB_DUMP_DIR}" ozo-log
        # ElseIf determine if making the directory private succeeds
        elif chmod 0700 -- "${MARIADB_DUMP_DIR}"
        then
            # Success; log a warning so the operator sees the change
            LEVEL="warning" MESSAGE="Dump directory ${MARIADB_DUMP_DIR} was accessible to other users (mode ${mode}); changed it to mode 0700." ozo-log
        else
            # Failure; log a warning (dump files are kept private either way)
            LEVEL="warning" MESSAGE="Dump directory ${MARIADB_DUMP_DIR} is accessible to other users (mode ${mode}) and could not be changed to mode 0700; dump files are kept private." ozo-log
        fi
    fi
    # Determine if any existing dump files (from older versions) can be read by other users
    if [[ -n "$(find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f -name '*-mysqldump.sql*' -perm /077 -print -quit)" ]]
    then
        # Existing dump files are readable by others; determine if making them private succeeds
        if find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f -name '*-mysqldump.sql*' -perm /077 -exec chmod go-rwx -- {} +
        then
            # Success; log a warning
            LEVEL="warning" MESSAGE="Removed group and other permissions from existing dump files in ${MARIADB_DUMP_DIR}." ozo-log
        else
            # Failure; log and return
            LEVEL="err" MESSAGE="Could not remove group and other permissions from existing dump files in ${MARIADB_DUMP_DIR}." ozo-log
            return 1
        fi
    fi
    # Return
    return 0
}

function ozo-mariadb-dump-validate-configuration {
    # Function   : ozo-mariadb-dump-validate-configuration
    # Description: Performs a series of checks against the script configuration. Returns 0 (TRUE) if all checks pass and 1 (FALSE) if any check fails.

    # Control variables
    local RETURN=0 USERDEFVAR BINARY SERVICE owner mode
    # Determine if the configuration file exists
    if [[ -f "${MARIADB_DUMP_CONFIGURATION}" ]]
    then
        # Configuration file exists; determine if it is safe to source
        if ! ozo-mariadb-dump-check-config-file
        then
            # File is not safe; return
            return 1
        fi
        # Source the configuration file
        # shellcheck source=ozo-mariadb-backup.conf
        source "${MARIADB_DUMP_CONFIGURATION}"
        # Determine if an operator-managed option file is set
        if [[ -n "${MARIADB_DUMP_OPTION_FILE:-}" ]]
        then
            # Option file is set; determine if MARIADB_DUMP_AUTH is also set to another mode
            if [[ -n "${MARIADB_DUMP_AUTH:-}" && "${MARIADB_DUMP_AUTH}" != "password" ]]
            then
                # Both are set; log
                LEVEL="err" MESSAGE="Set either MARIADB_DUMP_OPTION_FILE or MARIADB_DUMP_AUTH=\"${MARIADB_DUMP_AUTH}\", not both." ozo-log
                RETURN=1
            fi
            # Use the option-file mode
            AUTH_MODE="option-file"
            # Determine if the option file does not exist
            if [[ ! -f "${MARIADB_DUMP_OPTION_FILE}" ]]
            then
                # Option file does not exist; log
                LEVEL="err" MESSAGE="MARIADB_DUMP_OPTION_FILE ${MARIADB_DUMP_OPTION_FILE} does not exist." ozo-log
                RETURN=1
            # ElseIf determine if the option file can't be checked, is owned by another user or is open to other users
            elif ! read -r owner mode < <(ozo-file-mode "${MARIADB_DUMP_OPTION_FILE}") || [[ "${owner}" != "${EUID}" ]] || (( (8#${mode}) & 8#077 ))
            then
                # Option file is unsafe; log
                LEVEL="err" MESSAGE="MARIADB_DUMP_OPTION_FILE ${MARIADB_DUMP_OPTION_FILE} must be owned by user ID ${EUID} with mode 0600 or stricter; refusing to use it." ozo-log
                RETURN=1
            fi
        else
            # No option file is set; determine if MARIADB_DUMP_AUTH is set
            if [[ -n "${MARIADB_DUMP_AUTH:-}" ]]
            then
                # MARIADB_DUMP_AUTH is set; use it
                AUTH_MODE="${MARIADB_DUMP_AUTH}"
            # ElseIf determine if a user name or password is set (every configuration written for 1.0.x sets both)
            elif [[ -n "${MARIADB_DUMP_USER:-}" || -n "${MARIADB_DUMP_PASS:-}" ]]
            then
                # User name or password is set; keep password authentication, as in 1.0.x
                AUTH_MODE="password"
            else
                # Neither is set; use socket authentication
                AUTH_MODE="socket"
            fi
            # Switch on the authentication mode to check its settings
            case "${AUTH_MODE}" in
                password)
                    # Mode is password; use the user name and password from the configuration file
                    # Iterate over the user name and password variables
                    for USERDEFVAR in MARIADB_DUMP_USER MARIADB_DUMP_PASS
                    do
                        # Determine if the variable is not set
                        if [[ -z "${!USERDEFVAR:-}" ]]
                        then
                            # Variable is not set; log
                            LEVEL="err" MESSAGE="User-defined variable ${USERDEFVAR} is not set." ozo-log
                            RETURN=1
                        fi
                    done
                    # Determine if the user name or password contains a line break
                    if [[ "${MARIADB_DUMP_USER:-}${MARIADB_DUMP_PASS:-}" == *$'\n'* ]]
                    then
                        # Line break is found; log an error
                        LEVEL="err" MESSAGE="MARIADB_DUMP_USER and MARIADB_DUMP_PASS must not contain a line break." ozo-log
                        RETURN=1
                    fi
                    ;;
                socket)
                    # Mode is socket; connect over the Unix socket as MARIADB_DUMP_SOCKET_USER (default root), with no stored password
                    SOCKET_USER="${MARIADB_DUMP_SOCKET_USER:-root}"
                    # Determine if the socket user name contains a line break
                    if [[ "${SOCKET_USER}" == *$'\n'* ]]
                    then
                        # Line break is found; log an error
                        LEVEL="err" MESSAGE="MARIADB_DUMP_SOCKET_USER must not contain a line break." ozo-log
                        RETURN=1
                    fi
                    # Determine if a password is still set; it is not used and is better removed
                    if [[ -n "${MARIADB_DUMP_PASS:-}" ]]
                    then
                        # Password is set; log a warning
                        LEVEL="warning" MESSAGE="MARIADB_DUMP_PASS is set but not used with socket authentication; remove it from ${MARIADB_DUMP_CONFIGURATION}." ozo-log
                    fi
                    ;;
                *)
                    # Mode is not valid; log
                    LEVEL="err" MESSAGE="MARIADB_DUMP_AUTH must be \"password\" or \"socket\", not \"${AUTH_MODE}\"." ozo-log
                    RETURN=1
                    ;;
            esac
        fi
        # Determine if the dump directory is set
        if [[ -z "${MARIADB_DUMP_DIR:-}" ]]
        then
            # Dump directory is not set; log
            LEVEL="err" MESSAGE="User-defined variable MARIADB_DUMP_DIR is not set." ozo-log
            RETURN=1
        fi
        # Determine if the retention period is a whole number of days; if not, dumps still run but nothing is deleted
        if [[ ! "${MARIADB_DUMP_KEEP_DAYS:-}" =~ ^[0-9]+$ ]]
        then
            # Retention period is not valid; log and mark it invalid
            LEVEL="err" MESSAGE="MARIADB_DUMP_KEEP_DAYS must be a whole number of days, not \"${MARIADB_DUMP_KEEP_DAYS:-}\"; old dumps will not be deleted." ozo-log
            KEEP_DAYS_VALID=0
        fi
        # Determine if the MariaDB client programs are installed
        if command -v mariadb > /dev/null 2>&1 && command -v mariadb-dump > /dev/null 2>&1
        then
            # MariaDB programs are installed; use them
            CLIENT_BIN="mariadb"
            DUMP_BIN="mariadb-dump"
        # ElseIf determine if the MySQL client programs are installed
        elif command -v mysql > /dev/null 2>&1 && command -v mysqldump > /dev/null 2>&1
        then
            # MySQL programs are installed; use them
            CLIENT_BIN="mysql"
            DUMP_BIN="mysqldump"
        else
            # Neither is installed; log
            LEVEL="err" MESSAGE="Missing mariadb and mariadb-dump (or mysql and mysqldump) binaries." ozo-log
            RETURN=1
        fi
        # Iterate over the other required binaries
        for BINARY in bzip2 chmod date find grep mkdir mv rm stat systemctl tail
        do
            # Determine if binary does not exist
            if ! command -v "${BINARY}" > /dev/null 2>&1
            then
                # Binary does not exist; log
                LEVEL="err" MESSAGE="Missing ${BINARY} binary." ozo-log
                RETURN=1
            fi
        done
        # Find the running database service (MariaDB, or MySQL)
        SERVICE=""
        # Iterate over the service names; the empty name ends the list with none found
        for SERVICE in mariadb mysqld mysql ""
        do
            # Determine if the service is running
            if [[ -n "${SERVICE}" ]] && systemctl is-active --quiet "${SERVICE}"
            then
                # Service is running; stop looking
                break
            fi
        done
        # Determine if no service is running
        if [[ -z "${SERVICE}" ]]
        then
            # No service is running; log
            LEVEL="err" MESSAGE="MariaDB service is not running." ozo-log
            RETURN=1
        fi
    else
        # Configuration file does not exist; log
        LEVEL="err" MESSAGE="Missing configuration file ${MARIADB_DUMP_CONFIGURATION}" ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-mariadb-dump-write-option-file {
    # Function   : ozo-mariadb-dump-write-option-file
    # Description: Sets OPTION_FILE, the option file passed to the client programs with --defaults-file. In "password" and "socket" modes it writes a private temporary file, so the password is never on a command line, and copies the connection settings from the system's client option files (--defaults-file skips them): the socket, host, port and protocol in "password" mode, and only the socket in "socket" mode, which always connects over the socket. Returns 1 (FALSE) if the file cannot be written.

    # Control variable
    local line
    # Determine if the operator supplied an option file
    if [[ "${AUTH_MODE}" == "option-file" ]]
    then
        # Operator supplied an option file; use it and return
        OPTION_FILE="${MARIADB_DUMP_OPTION_FILE}"
        return 0
    fi
    # Write a private temporary option file
    OPTION_FILE="${WORK_DIR}/client.cnf"
    {
        # Write the client section
        printf '[client]\n'
        # Determine if the mode is socket
        if [[ "${AUTH_MODE}" == "socket" ]]
        then
            # Mode is socket; connect as the socket user, over the Unix socket even if the system's client settings name a host or TCP
            printf 'user=%s\n' "$(ozo-option-value "${SOCKET_USER}")"
            printf 'protocol=socket\n'
        else
            # Mode is password; write the user name and password
            printf 'user=%s\n' "$(ozo-option-value "${MARIADB_DUMP_USER}")"
            printf 'password=%s\n' "$(ozo-option-value "${MARIADB_DUMP_PASS}")"
        fi
        # Determine if my_print_defaults is installed, to copy connection settings (not credentials) from the system's client option files
        if command -v my_print_defaults > /dev/null 2>&1
        then
            # It is installed; iterate over the client options
            while IFS= read -r line
            do
                # Switch on the option to copy only the connection settings (only the socket path in socket mode)
                case "${AUTH_MODE}:${line}" in
                    *:--socket=*|password:--host=*|password:--port=*|password:--protocol=*)
                        # Option is a connection setting; write it
                        line="${line#--}"
                        printf '%s=%s\n' "${line%%=*}" "$(ozo-option-value "${line#*=}")"
                        ;;
                esac
            done < <(my_print_defaults client client-server client-mariadb 2> /dev/null)
        fi
    } > "${OPTION_FILE}" || {
        # Writing failed; log and return
        LEVEL="err" MESSAGE="Could not write the temporary option file ${OPTION_FILE}." ozo-log
        return 1
    }
    # Return
    return 0
}

function ozo-mariadb-dump-preflight {
    # Function   : ozo-mariadb-dump-preflight
    # Description: Checks the account's global privileges, logs a warning naming any that are missing, and sets DUMP_OPTS (events are dumped only if the account has EVENT; without it every dump would fail). Missing privileges never stop the run.

    # Control variables
    local privileges privilege list missing=() user_query
    # Set the dump options
    DUMP_OPTS=(
        --single-transaction
        --routines
        --triggers
        --default-character-set=utf8mb4
        --no-tablespaces
        --flush-logs
        --ignore-table=mysql.event
    )
    # Set the query for the account's own global privileges
    user_query="SELECT PRIVILEGE_TYPE FROM information_schema.USER_PRIVILEGES WHERE GRANTEE = CONCAT(QUOTE(SUBSTRING_INDEX(CURRENT_USER(), '@', 1)), '@', QUOTE(SUBSTRING_INDEX(CURRENT_USER(), '@', -1)))"
    # Determine if the privileges can't be read
    if ! privileges="$("${CLIENT_BIN}" "--defaults-file=${OPTION_FILE}" -N -B -r -e "${user_query}" 2> "${ERRFILE}")"
    then
        # Privileges can't be read; log a warning and return without --events
        LEVEL="warning" MESSAGE="Could not check the account's privileges; events will not be dumped." ozo-log
        ozo-log-file warning "${CLIENT_BIN}" "${ERRFILE}"
        return 0
    fi
    # Iterate over the privileges the backup needs
    for privilege in SELECT "SHOW VIEW" TRIGGER EVENT RELOAD
    do
        # Determine if the account lacks the privilege
        if ! grep -qxF -- "${privilege}" <<< "${privileges}"
        then
            # Privilege is missing; add it to the list
            missing+=("${privilege}")
        fi
    done
    # Determine if any privilege is missing
    if (( ${#missing[@]} > 0 ))
    then
        # Privileges are missing; build a comma-separated list and log a warning
        list="${missing[0]}"
        # Iterate over the rest of the missing privileges
        for privilege in "${missing[@]:1}"
        do
            list="${list}, ${privilege}"
        done
        LEVEL="warning" MESSAGE="The backup account lacks global privileges: ${list}. Without TRIGGER, triggers are left out of the dumps; without EVENT, events are. Grant them with: GRANT ${list} ON *.* TO the backup account (see the README)." ozo-log
    fi
    # Determine if the account has EVENT
    if grep -qxF -- "EVENT" <<< "${privileges}"
    then
        # Account has EVENT; dump events too
        DUMP_OPTS+=(--events)
    fi
    # Return
    return 0
}

function ozo-mariadb-dump-find-nontransactional {
    # Function   : ozo-mariadb-dump-find-nontransactional
    # Description: Fills NONTRANSACTIONAL (database name to a list of tables) with tables that are not InnoDB, which --single-transaction does not keep consistent. Failure only means no warnings.

    # Control variables
    local schema tables
    # Empty the list
    NONTRANSACTIONAL=()
    # Iterate over the databases that have tables that aren't InnoDB
    while IFS=$'\t' read -r schema tables
    do
        # Determine if the line names a database
        if [[ -n "${schema}" ]]
        then
            # Line names a database; remember its tables
            NONTRANSACTIONAL["${schema}"]="${tables}"
        fi
    done < <("${CLIENT_BIN}" "--defaults-file=${OPTION_FILE}" -N -B -r -e "SELECT TABLE_SCHEMA, GROUP_CONCAT(CONCAT(TABLE_NAME, ' (', ENGINE, ')') ORDER BY TABLE_NAME SEPARATOR ', ') FROM information_schema.TABLES WHERE TABLE_TYPE = 'BASE TABLE' AND ENGINE <> 'InnoDB' AND TABLE_SCHEMA NOT IN ('mysql', 'information_schema', 'performance_schema', 'sys') GROUP BY TABLE_SCHEMA" 2> /dev/null)
    # Return
    return 0
}

function ozo-mariadb-dump-is-skipped {
    # Function   : ozo-mariadb-dump-is-skipped
    # Description: Returns 0 (TRUE) if the database name is one of the space-separated names in MARIADB_DUMP_SKIP_DB (whole names only) and 1 (FALSE) if it is not.
    # Arguments  :
    #   $1       : The database name.

    # Control variables
    local name="$1" skip
    local -a skips=()
    # Split MARIADB_DUMP_SKIP_DB into names
    read -r -a skips <<< "${MARIADB_DUMP_SKIP_DB:-}"
    # Iterate over the names to skip
    for skip in "${skips[@]}"
    do
        # Determine if the name matches
        if [[ "${skip}" == "${name}" ]]
        then
            # Name matches; return
            return 0
        fi
    done
    # No name matches; return
    return 1
}

function ozo-mariadb-dump-is-complete {
    # Function   : ozo-mariadb-dump-is-complete
    # Description: Returns 0 (TRUE) if a compressed dump decompresses end to end and its last line is the "-- Dump completed" trailer, and 1 (FALSE) if not.
    # Arguments  :
    #   $1       : The compressed dump file.

    # Decompress the dump and check its last line
    bzip2 -dc -- "$1" | tail -n 1 | grep -q '^-- Dump completed'
}

function ozo-mariadb-dump-retention {
    # Function   : ozo-mariadb-dump-retention
    # Description: Deletes this database's dump files older than MARIADB_DUMP_KEEP_DAYS days. Matches only this database's own file names (timestamp, exact name, suffix). Returns 1 (FALSE) if find fails.
    # Arguments  :
    #   $1       : The database name.

    # Control variables
    local ts='[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]' name
    # Escape the database name for find
    name="$(ozo-glob-escape "$1")"
    # Delete this database's dump files older than MARIADB_DUMP_KEEP_DAYS days
    find "${MARIADB_DUMP_DIR}/" -maxdepth 1 -type f \
        \( -name "${ts}-${name}-mysqldump.sql.bz2" \
        -o -name "${ts}-${name}-mysqldump.sql.bz2.partial" \
        -o -name "${ts}-${name}-mysqldump.sql" \) \
        -mtime +"${MARIADB_DUMP_KEEP_DAYS}" -delete
}

function ozo-mariadb-dump-database {
    # Function   : ozo-mariadb-dump-database
    # Description: Dumps one database through bzip2 to a temporary ".partial" name, checks the dump is complete, renames it to its final name and runs retention for that database. On failure, removes the partial file, logs the client's errors and leaves older dumps alone. Returns 0 (TRUE) on success and 1 (FALSE) on failure.
    # Arguments  :
    #   $1       : The database name.

    # Control variables
    local database="$1" final
    # Set the final and partial file names
    final="${MARIADB_DUMP_DIR}/$(date +%Y%m%d-%H%M%S)-${database}-mysqldump.sql.bz2"
    CURRENT_PARTIAL="${final}.partial"
    # Determine if the dump and its compression succeeded
    if "${DUMP_BIN}" "--defaults-file=${OPTION_FILE}" "${DUMP_OPTS[@]}" -- "${database}" 2> "${ERRFILE}" | bzip2 -c > "${CURRENT_PARTIAL}"
    then
        # Dump succeeded; determine if it is complete and can be renamed to its final name
        if ozo-mariadb-dump-is-complete "${CURRENT_PARTIAL}" && mv -f -- "${CURRENT_PARTIAL}" "${final}"
        then
            # Dump is complete and renamed; log any warnings from the client
            CURRENT_PARTIAL=""
            ozo-log-file warning "${DUMP_BIN} (${database})" "${ERRFILE}"
            # Determine if the retention period is valid and removing this database's old dump files fails
            if (( KEEP_DAYS_VALID )) && ! ozo-mariadb-dump-retention "${database}"
            then
                # Retention failed; log and return
                LEVEL="err" MESSAGE="Error removing old dumps of ${database}." ozo-log
                return 1
            fi
            # Log and return
            LEVEL="info" MESSAGE="Successfully dumped database ${database}." ozo-log
            return 0
        fi
        # Dump is incomplete or could not be renamed; log
        LEVEL="err" MESSAGE="Dump of ${database} is incomplete (no \"-- Dump completed\" trailer) or could not be renamed; removed it." ozo-log
    fi
    # Failure; remove the partial file, log and return
    rm -f -- "${CURRENT_PARTIAL}"
    CURRENT_PARTIAL=""
    LEVEL="err" MESSAGE="Error dumping ${database}" ozo-log
    ozo-log-file err "${DUMP_BIN} (${database})" "${ERRFILE}"
    return 1
}

function ozo-mariadb-dump-databases {
    # Function   : ozo-mariadb-dump-databases
    # Description: Generates a list of databases and performs a dump of each, skipping databases in MARIADB_DUMP_SKIP_DB. Returns 0 (TRUE) if all databases dump and 1 (FALSE) if any one job fails.

    # Control variables
    local RETURN=0 DATABASES DATABASE
    # Determine if listing the databases, one per line, fails
    if ! DATABASES="$("${CLIENT_BIN}" "--defaults-file=${OPTION_FILE}" -N -B -r -e 'SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME' 2> "${ERRFILE}")"
    then
        # Listing failed; log and return
        LEVEL="err" MESSAGE="Could not list databases; check the credentials and the server." ozo-log
        ozo-log-file err "${CLIENT_BIN}" "${ERRFILE}"
        return 1
    fi
    # Determine if DATABASES is not null
    if [[ -n "${DATABASES}" ]]
    then
        # DATABASES is not null; check the privileges and find the tables that aren't InnoDB
        ozo-mariadb-dump-preflight
        ozo-mariadb-dump-find-nontransactional
        # Iterate over the databases
        while IFS= read -r DATABASE
        do
            # Determine if the database is found in MARIADB_DUMP_SKIP_DB
            if ozo-mariadb-dump-is-skipped "${DATABASE}"
            then
                # Database is found in MARIADB_DUMP_SKIP_DB; skip it
                LEVEL="warning" MESSAGE="Database ${DATABASE} found in MARIADB_DUMP_SKIP_DB; skipping." ozo-log
            # ElseIf determine if the name is empty or contains a slash or a control character
            elif [[ -z "${DATABASE}" || "${DATABASE}" == */* || "${DATABASE}" == *[[:cntrl:]]* ]]
            then
                # Name can't be used safely in a file name; log
                LEVEL="err" MESSAGE="Database name \"${DATABASE//[[:cntrl:]]/?}\" contains a slash or a control character and cannot be dumped to a file; add it to MARIADB_DUMP_SKIP_DB to skip it." ozo-log
                RETURN=1
            else
                # Name is safe; determine if the database has tables that --single-transaction can't keep consistent
                if [[ -n "${NONTRANSACTIONAL[${DATABASE}]:-}" ]]
                then
                    # Database has such tables; log a warning
                    LEVEL="warning" MESSAGE="Database ${DATABASE} has tables that are not InnoDB and may be inconsistent in the dump: ${NONTRANSACTIONAL[${DATABASE}]}" ozo-log
                fi
                # Determine if dumping the database fails
                if ! ozo-mariadb-dump-database "${DATABASE}"
                then
                    # Dump failed; set return
                    RETURN=1
                fi
            fi
        done <<< "${DATABASES}"
    else
        # No databases found; log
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
            # Output directory exists or has been created; determine if writing the option file or dumping the databases fails
            if ! ozo-mariadb-dump-write-option-file || ! ozo-mariadb-dump-databases
            then
                # Option file or dumps failed; log
                LEVEL="err" MESSAGE="Error dumping databases" ozo-log
                RETURN=1
            fi
        else
            # Output directory does not exist and could not be created; log
            LEVEL="err" MESSAGE="Output directory not found and could not be created" ozo-log
            RETURN=1
        fi
        # Determine if the retention period is invalid, which fails the run even when the dumps succeed
        if (( ! KEEP_DAYS_VALID ))
        then
            # Retention period is invalid; set return
            RETURN=1
        fi
    else
        # Configuration failed to validate; log
        LEVEL="err" MESSAGE="Configuration did not validate" ozo-log
        RETURN=1
    fi
    # Return
    return ${RETURN}
}

function ozo-mariadb-dump-cleanup {
    # Function   : ozo-mariadb-dump-cleanup
    # Description: Runs on exit: removes a partial dump left by an interrupted run and the private work directory (which holds the temporary option file), and logs an unexpected stop.

    # Keep the exit status
    local status=$?
    # Determine if a partial dump is left
    if [[ -n "${CURRENT_PARTIAL:-}" ]]
    then
        # Partial dump is left; remove it
        rm -f -- "${CURRENT_PARTIAL}"
    fi
    # Determine if the work directory exists
    if [[ -n "${WORK_DIR:-}" ]]
    then
        # Work directory exists; remove it
        rm -rf -- "${WORK_DIR}"
    fi
    # Determine if the run did not finish
    if (( ! FINISHED ))
    then
        # Run did not finish; log and exit 1
        LEVEL="err" MESSAGE="OZO MariaDB Backup stopped unexpectedly (exit status ${status})." ozo-log
        exit 1
    fi
}

function main {
    # Function   : main
    # Description: Runs the backup and exits 0 on success or 1 on any failure.

    # Stop on errors, unset variables and pipeline failures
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
    # Clean up on exit, and exit 1 on an interrupt
    trap ozo-mariadb-dump-cleanup EXIT
    trap 'exit 1' INT TERM HUP
    # Log a process start message
    LEVEL="info" MESSAGE="OZO MariaDB Backup process starting." ozo-log
    # Determine if flock is missing
    if ! command -v flock > /dev/null 2>&1
    then
        # flock is missing; log and set the exit status
        LEVEL="err" MESSAGE="Missing flock binary." ozo-log
        EXIT=1
    # ElseIf determine if the lock file can't be opened (file descriptor 9 stays open, holding the lock, until the script exits)
    elif ! { exec 9>> "${LOCK_FILE}"; } 2> /dev/null
    then
        # Lock file can't be opened; log and set the exit status
        LEVEL="err" MESSAGE="Unable to open lock file ${LOCK_FILE}." ozo-log
        EXIT=1
    # ElseIf determine if another run holds the lock; overlapping runs would dump the same databases twice and race over retention
    elif ! flock -n 9
    then
        # Another run holds the lock; log and set the exit status
        LEVEL="err" MESSAGE="Another OZO MariaDB Backup run is in progress (lock ${LOCK_FILE} is held); not starting." ozo-log
        EXIT=1
    # ElseIf determine if creating a private work directory fails; it holds the temporary option file and the clients' error output
    elif ! WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ozo-mariadb-backup.XXXXXXXXXX")"
    then
        # Directory could not be created; log and set the exit status
        WORK_DIR=""
        LEVEL="err" MESSAGE="Could not create a temporary directory." ozo-log
        EXIT=1
    else
        # Directory was created; set the client error file
        ERRFILE="${WORK_DIR}/client.err"
        # Determine if ozo-mariadb-backup succeeded; unexpected output is logged rather than mailed by cron
        if ozo-mariadb-dump-program-loop > /dev/null 2> "${WORK_DIR}/script.err"
        then
            # Success; log
            LEVEL="info" MESSAGE="Finished MariaDB Backup with success." ozo-log
        else
            # Failure; log and set the exit status
            LEVEL="err" MESSAGE="Finished MariaDB Backup with errors." ozo-log
            EXIT=1
        fi
        # Log any unexpected output
        ozo-log-file warning "ozo-mariadb-backup.sh" "${WORK_DIR}/script.err"
    fi
    # Log a process complete message
    LEVEL="info" MESSAGE="OZO MariaDB Backup process complete." ozo-log
    # Mark the run finished, so cleanup doesn't report a failure
    FINISHED=1
    # Exit
    exit "${EXIT}"
}

# MAIN
# The configuration file; the environment may override it (for tests), and the default is unchanged
MARIADB_DUMP_CONFIGURATION="${MARIADB_DUMP_CONFIGURATION:-/etc/ozo-mariadb-backup.conf}"
# The lock file that stops overlapping runs; the environment may override it (for tests)
LOCK_FILE="${OZO_MARIADB_BACKUP_LOCKFILE:-/run/lock/ozo-mariadb-backup.lock}"
# Run main unless the file is being sourced (by the tests)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]
then
    main "$@"
fi
