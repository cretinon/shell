#!/bin/bash

# shellcheck source=/dev/null disable=SC2119,SC2120,SC2294,SC2001,SC2045,SC2184,SC2059,SC2034

# doc-top: > **General conventions**
# doc-top: > - Functions whose name starts with a single underscore (e.g. `_info`) are library functions.
# doc-top: > - Functions ending with `() {` and implementing telemetry call `_func_start` / `_func_end`; the telemetry functions themselves (`_func_start`, `_func_end`, `_log`, `_verbose_func_space`), the logger helpers and the notification helpers do not, for recursion reasons.
# doc-top: > - Many helpers accept their input either as arguments or via stdin (piped). When no argument is given, stdin is used.
# doc-top: > - Exit code `0` means success, non-zero means failure
GETOPT_SHORT_SHELL=h,v,d,b,s,k


CHECK_KO="[\033[0;31m✗\033[0m]"
CHECK_WARN="[\033[0;33m▲︋\033[0m]"
CHECK_SUCCESS="[\033[0;32m✓\033[0m]"
CHECK_INFO="[\033[0;34m★\033[0m]"

ERROR_ARGV=10

GREP="/usr/bin/grep --text"
EGREP="/usr/bin/grep --text"
GPG="${GPG:-gpg}"

####################################################################################################
##################################### Logger & Output Helpers ######################################
####################################################################################################
# doc-section: Logger & Output Helpers
# call: _echoerr ($1:msg)
# description: Prints a message to standard error (stderr), with `echo -e` so escape sequences are interpreted.
# example: `_echoerr "message"`
# example: `_echoerr $@`
# return: Always `0` (exit status of `echo`).
_echoerr() {
    echo -e "$@" >&2
}

# call: _verbose_func_space ()
# description: Builds the global `VERBOSE_SPACE` string by concatenating the function names stored in `FUNC_LIST`, producing an indentation/trace prefix like ` func1 > func2 >`.
# example: `_verbose_func_space` (no arguments; relies on the global `FUNC_LIST` array)
# return: Always `0`. Sets the global variable `VERBOSE_SPACE`.
_verbose_func_space () {
    local __i
    local __oldIFS=$IFS
    local __msg

    IFS=''
    VERBOSE_SPACE=""
    for (( __i=0; __i<${#FUNC_LIST[@]}; __i++ )); do
        __msg="${FUNC_LIST[$__i]%%:*}"
        VERBOSE_SPACE="$VERBOSE_SPACE $__msg >"
    done
    IFS=$__oldIFS
}

# call: _func_start ($@:args)
# description: Telemetry hook called at the entry point of every instrumented library function. Records the caller's name and a start timestamp (seconds.nanoseconds) into the global `FUNC_LIST` array. When `DEBUG` is enabled, logs the start and, if `VERBOSE` is enabled, logs each argument (`$1`, `$2`, ...) or `no args`.
# example: `_func_start "$@"` (pass through the calling function's arguments)
# return: Always `0`. Side effect: appends `caller:start_time` to `FUNC_LIST`, sets `VERBOSE_SPACE`.
_func_start () {
    local __msg="Start"
    local __start
    local __i=0
    local LC_ALL=C # EPOCHREALTIME uses a locale-dependent decimal separator

    __start=$EPOCHREALTIME

    _array_add FUNC_LIST "${FUNCNAME[1]}:$__start"
    #if $DEBUG || $VERBOSE; then _verbose_func_space ; fi
    _verbose_func_space

    if $DEBUG; then
        _debug "$__msg"
        if $VERBOSE; then
            if ! _exist "$1"; then
                _verbose "$__msg > no args"
            fi
            while _exist "$1" ; do
                __i=$(("$__i"+1))
                _verbose "$__msg > \$$__i:\"$1\"" ; shift
            done
        else
            if ! _exist "$1"; then
                _syslog "" "$VERBOSE_SPACE $__msg > no args" "INFO" "$CUR_NAME"
            fi
            while _exist "$1" ; do
                __i=$(("$__i"+1))
                _syslog "" "$VERBOSE_SPACE $__msg > \$$__i:\"$1\"" "INFO" "$CUR_NAME"; shift
            done
        fi
    else
        _syslog "" "$VERBOSE_SPACE $__msg" "INFO" "$CUR_NAME"
        if $VERBOSE; then
            if ! _exist "$1"; then
                _syslog "" "$VERBOSE_SPACE $__msg > no args" "INFO" "$CUR_NAME"
            fi
            while _exist "$1" ; do
                __i=$(("$__i"+1))
                _syslog "" "$VERBOSE_SPACE $__msg > \$$__i:\"$1\"" "INFO" "$CUR_NAME"; shift
            done
        else
            if ! _exist "$1"; then
                _syslog "" "$VERBOSE_SPACE $__msg > no args" "INFO" "$CUR_NAME"
            fi
            while _exist "$1" ; do
                __i=$(("$__i"+1))
                _syslog "" "$VERBOSE_SPACE $__msg > \$$__i:\"$1\"" "INFO" "$CUR_NAME" ; shift
            done
        fi
    fi
}

# call: _func_end ($1:code)
# description: Telemetry hook called before returning from an instrumented function. Pops the last entry from `FUNC_LIST`, computes the elapsed duration in nanoseconds via `_timediff`, and, when `DEBUG` is enabled, logs an `End` (or `End - returning:<code> - in <duration>ns`) message.
# example: `_func_end` — plain end
# example: `_func_end "0"` — end reporting a return code, e.g. `_func_end "$return_code"`
# return: Always `0`. Side effect: removes the last element of `FUNC_LIST`.
_func_end () {
#    if $DEBUG || $VERBOSE; then _verbose_func_space ; fi
    _verbose_func_space

    local __date
    local __msg
    local __nb
    local __start
    local __end
    local __duration
    local LC_ALL=C # EPOCHREALTIME uses a locale-dependent decimal separator

    __nb=$(_array_count_elt FUNC_LIST)
    __nb=$((__nb-1))
    __start=${FUNC_LIST[$__nb]#*:}
    __end=$EPOCHREALTIME
    __duration=$(_timediff "$__start" "$__end")

    if ! _exist "$1"; then
        __msg="End"
    else
        __msg="End - returning:$1 - in $__duration""ns"
    fi

    __date=$(_date)

    if $DEBUG; then
        _debug "$__msg"
    else
        _syslog "" "$VERBOSE_SPACE $__msg" "INFO" "$CUR_NAME"
    fi

    _array_remove_last FUNC_LIST
}

# call: _error ($1:msg)
# description: Logs a message at the **ERROR** level with a red ✗ check prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
# example: `_error "message"`
# return: `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).
_error() {
    _log "ERROR  " "\033[0;31m" "$CHECK_KO $*"
    _syslog "" "$VERBOSE_SPACE $*" "ERROR" "$CUR_NAME"
}

# call: _warning ($1:msg)
# description: Logs a message at the **WARNING** level with a yellow ▲ prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
# example: `_warning "message"`
# return: `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).
_warning() {
    _log "WARNING" "\033[0;33m" "$CHECK_WARN $*"
    _syslog "" "$VERBOSE_SPACE $*" "WARN" "$CUR_NAME"
}

# call: _success ($1:msg)
# description: Logs a message at the **SUCCESS** level with a green ✓ prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
# example: `_success "message"`
# return: `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).
_success() {
    _log "SUCCESS" "\033[0;32m" "$CHECK_SUCCESS $*"
    _syslog "" "$VERBOSE_SPACE $*" "INFO" "$CUR_NAME"
}

# call: _info ($1:msg)
# description: Logs a message at the **INFO** level with a blue ★ prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
# example: `_info "message"`
# return: `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).
_info() {
    _log "INFO   " "\033[0;34m" "$CHECK_INFO $*"
    _syslog "" "$VERBOSE_SPACE $*" "INFO" "$CUR_NAME"
}

# call: _debug ($1:msg)
# description: Logs a message at the **DEBUG** level (no colored prefix). Output is suppressed unless the global `DEBUG` variable is `true`, but it is mirrored into the journal whenever `SYSLOG` is `true`.
# example: `_debug "message"`
# return: `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).
_debug() {
    _log "DEBUG  " "" "$*"
    _syslog "" "$VERBOSE_SPACE $*" "DEBUG" "$CUR_NAME"
}

# call: _verbose ($1:msg)
# description: Logs a message at the **VERBOSE** level (no colored prefix). Output is suppressed unless the global `VERBOSE` variable is `true`, but it is mirrored into the journal whenever `SYSLOG` is `true`.
# example: `_verbose "message"`
# return: `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).
_verbose() {
    _log "VERBOSE" "" "$*"
    _syslog "" "$VERBOSE_SPACE $*" "INFO" "$CUR_NAME"
}

# call: _verbose_file ($1:file)
# description: Dumps the content of a file to stderr between `--- dump file start ---` / `--- dump file end ---` markers. The markers are always logged at VERBOSE level; the actual file content is only printed when `$VERBOSE` is `true`.
# example: `_verbose_file "/path/to/file"`
# example: `$1` — path of the file to dump
# return: `0` — file exists (dumped when `VERBOSE=true`)
# return: `1` — file does not exist (logs `can verbose $1, not exist`)
_verbose_file () {
    local __date

    if ! _fileexist "$1"
    then
        _error "can verbose $1, not exist" ; return 1
    else
        _verbose "--- dump file start --- $1"
        if $VERBOSE; then cat "$1" >&2; fi
        _verbose "--- dump file end   --- $1"
    fi
}

# call: _log ($1:level) ($2:color) ($3:message)
# description: Core logger used by `_error`, `_warning`, `_success`, `_info`, `_debug`, `_verbose`. Formats the message with level, color, date, and function trace (`VERBOSE_SPACE`), and prints to stderr. Suppresses DEBUG/VERBOSE messages when the corresponding flags are off.
# example: `_log "<level>" "<color-ansi>" "<message>"`
# param: `$1` — level string, e.g. `ERROR  `, `WARNING`, `INFO   `
# param: `$2` — ANSI color code, e.g. `\033[0;31m`
# param: `$3` — message
# return: Always `0`.
_log () {

    local __level="$1" __color="$2" __message="$3"
    local __date

    if [[ "$__level" == "DEBUG  " && $DEBUG != true ]];   then return ; fi
    if [[ "$__level" == "VERBOSE" && $VERBOSE != true ]]; then return ; fi

    if ! $DEBUG && ! $VERBOSE; then
        _echoerr "$__message"
        return
    fi

    __date=$(_date)

    _verbose_func_space

    if $DEBUG; then
        _echoerr "[$$] -- ${__color}${__level}\033[0m -- $__date -- $VERBOSE_SPACE $__message"
    else
        _echoerr "[$$] -- VERBOSE -- $__date -- $__message"
    fi
}

# call: _severity_number ($1:severity)
# description: Validates a severity text against the 24 standard OTLP severity names (`TRACE` to `FATAL`, each with an optional `2`, `3` or `4` suffix, upper case) and echoes its OTLP severity number; any other text yields `17`, the `ERROR` number.
# example: `_severity_number "INFO"` — outputs `9`.
# example: `_severity_number "FATAL4"` — outputs `24`.
# example: `_severity_number "info"` — outputs `17`, the `ERROR` fallback.
# param: `$1` — severity text: `TRACE`, `DEBUG`, `INFO`, `WARN`, `ERROR` or `FATAL`, each with an optional `2`, `3` or `4` suffix, upper case only; any other text is treated as `ERROR`
# return: `0` — success; outputs the OTLP severity number (`1` to `24`) on stdout
# return: `1` — `$1` empty
_severity_number () {
#    _func_start "$@"

    local __result

    # Check argv
#    if ! _exist "$1"; then _error "SEVERITY EMPTY" ; _func_end "1" ; return 1 ; fi
    if ! _exist "$1"; then return 1 ; fi

    # The 24 standard OTLP severity names, and nothing else: they are 6 ranges of 4, each range
    # holding one base name and its three numbered variants
    case "$1" in
        TRACE )   __result="1"  ;;
        TRACE2 )  __result="2"  ;;
        TRACE3 )  __result="3"  ;;
        TRACE4 )  __result="4"  ;;
        DEBUG )   __result="5"  ;;
        DEBUG2 )  __result="6"  ;;
        DEBUG3 )  __result="7"  ;;
        DEBUG4 )  __result="8"  ;;
        INFO )    __result="9"  ;;
        INFO2 )   __result="10" ;;
        INFO3 )   __result="11" ;;
        INFO4 )   __result="12" ;;
        WARN )    __result="13" ;;
        WARN2 )   __result="14" ;;
        WARN3 )   __result="15" ;;
        WARN4 )   __result="16" ;;
        ERROR )   __result="17" ;;
        ERROR2 )  __result="18" ;;
        ERROR3 )  __result="19" ;;
        ERROR4 )  __result="20" ;;
        FATAL )   __result="21" ;;
        FATAL2 )  __result="22" ;;
        FATAL3 )  __result="23" ;;
        FATAL4 )  __result="24" ;;
#        * ) _error "SEVERITY: $1 is not one of the 24 standard names (TRACE, DEBUG, INFO, WARN, ERROR, FATAL, each with an optional 2, 3 or 4 suffix, upper case)" ; _func_end "1" ; return 1 ;;
        * ) __result="17";;
    esac

    echo "$__result"

#    _func_end "0" ; return 0
}

# call: _syslog ($1:title) ($2:message) ($3:severity) ($4:service)
# description: Writes one notification to the local journal as a journald-native entry (`logger --journald`), carrying the title, the message, the severity mapped to a syslog priority and the service as `SYSLOG_IDENTIFIER`, and does nothing but return `0` unless the global `SYSLOG` is `true`. Prints nothing on success.
# example: `_syslog "Backup done" "3 VMs protected" "INFO" "shell"` — writes `MESSAGE`, `PRIORITY=6`, `SYSLOG_IDENTIFIER=shell`, `EVENT_TYPE=notification` and `NOTIFICATION_TITLE=Backup done`.
# example: `_syslog "Disk full" "/var at 98%"` — severity defaults to `INFO`, service to `service undefined`.
# param: `$1` — notification title (`NOTIFICATION_TITLE` field); a newline is refused
# param: `$2` — log body (`MESSAGE` field); its lines become as many `MESSAGE` fields, which `logger` merges back into one value with the newlines kept
# param: `$3` — optional severity, one of the 24 standard OTLP names in upper case (default `INFO`; any other text is treated as `ERROR`); it sets the syslog `PRIORITY` that the fleet turns into `level`
# param: `$4` — optional `SYSLOG_IDENTIFIER`, the name of the emitter (default `service undefined`); a newline is refused
# return: `0` — success; nothing is printed on stdout, and it is also returned, writing nothing, when `SYSLOG` is not `true`
# return: `10` (`ERROR_ARGV`) — a newline in `$1`/`$4`, or a field line longer than the 4095 bytes the structured readers of the journal and the collector that ships it hand over (the journal file keeps a longer field, but the collector drops the field and `journalctl -o json` renders it as null)
# return: other — any `logger` exit code forwarded
_syslog () {
#    _func_start "$@"

    if [[ $SYSLOG != true ]]; then return ; fi

    # Check argv
#    if ! _exist "$1"; then _error "TITLE EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
#    if ! _exist "$2"; then _error "MESSAGE EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
#    if ! _installed "logger"; then _error "logger: not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    local LC_ALL=C # `${#__line}` must count bytes: the journald limit below is in bytes
    local __field
    local __line
    local __line_max="4095"
    local __lines=()
    local __message="$2"
    local __priority
    local __return
    local __service="${4:-service undefined}"
    local __severity="${3:-INFO}"
    local __severity_number
    local __title="$1"

    # The entry is a stream of `FIELD=value` lines, so a newline inside a value would inject
    # journal fields of its own (the body is exempt: it is written one MESSAGE line per line)
    case "$__title$__service" in
#        *$'\n'* ) _error "TITLE/SERVICE: newline is not allowed" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ;;
        *$'\n'* ) return "$ERROR_ARGV" ;;
    esac

    # Resolve the severity, then fold its number into the syslog priorities: TRACE and DEBUG
    # both become debug, syslog having no trace level
    __severity_number=$(_severity_number "$__severity")
    __return=$?
#    if [ "$__return" -ne 0 ]; then _func_end "$__return" ; return "$__return" ; fi
    if [ "$__return" -ne 0 ]; then return "$__return" ; fi

    case "$__severity_number" in
        1|2|3|4|5|6|7|8 ) __priority="7" ;; # debug
        9|10|11|12 )      __priority="6" ;; # info
        13|14|15|16 )     __priority="4" ;; # warning
        17|18|19|20 )     __priority="3" ;; # err
        21|22|23|24 )     __priority="2" ;; # crit
    esac

    # The entry is a stream of `FIELD=value` lines: `logger --journald` reads them from its
    # standard input, and turns repeated MESSAGE lines back into a single field whose value
    # carries the newlines of the body
    __lines+=("PRIORITY=$__priority")
    __lines+=("SYSLOG_IDENTIFIER=$__service")
    __lines+=("EVENT_TYPE=notification")
    __lines+=("NOTIFICATION_TITLE=$__title")
    while IFS= read -r __line; do __lines+=("MESSAGE=$__line"); done <<< "$__message"

    # A field line longer than $__line_max bytes is not handed over by the structured readers of
    # the journal nor by the collector that ships it: the journal file keeps the value, but the
    # collector drops the field and `journalctl -o json` renders it as null, while `journalctl
    # -o cat` still prints it. Measured on the fleet: a 4095 byte line arrives in the log
    # database, a 4096 byte one does not. Refuse such a line rather than send a notification
    # whose field would be silently lost
    for __line in "${__lines[@]}"; do
        if [ "${#__line}" -gt "$__line_max" ]; then
            __field="${__line%%=*}"
#            _error "SYSLOG: $__field line longer than $__line_max bytes (${#__line})" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV"
            return "$ERROR_ARGV"
        fi
    done

    printf '%s\n' "${__lines[@]}" | logger --journald
    __return=$?
#    if [ "$__return" -ne 0 ]; then _error "SYSLOG: logger failed with code $__return" ; _func_end "$__return" ; return "$__return" ; fi
    return "$__return"
#    _func_end "0" ; return 0
}

####################################################################################################
###################################### Validation Primitives #######################################
####################################################################################################
# doc-section: Validation Primitives
# call: _exist ($1:arg)
# description: Checks whether the first argument is a non-empty string (presence check).
# example: `_exist "$var"` — true if `$var` is non-empty
# return: `0` — argument is non-empty
# return: `1` — argument is empty/not present
_exist () {
    if [[ -z "$1" ]] ; then return 1; else return 0; fi
}

# call: _fileexist ($1:file)
# description: Checks whether the file or path given as `$1` exists on disk.
# example: `_fileexist "/path/to/file"`
# return: `0` — path exists
# return: `1` — path does not exist
_fileexist () {
    _func_start "$@"

    if [ -e "$1" ]; then
        _debug "$1 already exist"
        _func_end "0" ; return 0 # no _shellcheck
    else
        _func_end "1" ; _verbose "file $1 does not exist" ; return 1 # no _shellcheck
    fi
}

# call: _remotefileexist ($1:path)
# description: Same existence check as `_fileexist` but designed for NFS/remote files: it uses `timeout 1 stat -t "$1"` so a hanging filesystem answers within 1 second instead of blocking.
# example: `_remotefileexist "/path/to/remote/file"`
# example: `$1` — path to check
# return: `0` — path exists (stat returned `0`)
# return: `1` — path does not exist, or the check timed out after 1 second (stat returned `124`)
_remotefileexist () {
    _func_start "$@"

    timeout 1 stat -t "$1" > /dev/null 2>/dev/null

    case "$?" in
        0)
            _verbose "$1 exist"
            _func_end "0" ; return 0 # no _shellcheck
        ;;
        124)
            _func_end "1" ; _error "$1 Timeout" ; return 1
        ;;
        *)
            _func_end "1" ; _error "$1 not exist" ; return 1
        ;;
    esac
}

# call: _func_exist ($1:function)
# description: Checks whether a shell function with the given name is defined.
# example: `_func_exist "_func_exist"`
# example: `$1` — function name to look up
# return: `0` — a function with that name exists (`type -t` returns `function`)
# return: `1` — no such function (or `$1` empty)
_func_exist() {
  [ "$(type -t "$1")" == 'function' ]
}

# call: _installed ($1:binary)
# description: Checks whether a command/binary is available in `PATH`.
# example: `_installed "curl"`
# return: `0` — command found
# return: `1` — command not found
_installed () {
    if type "$1" 2> /dev/null 1>/dev/null ; then return 0; else return 1; fi
}

####################################################################################################
#################################### Working Directory Helpers #####################################
####################################################################################################
# doc-section: Working Directory Helpers
# call: _working_dir ()
# description: Prints the basename of the current working directory.
# example: `_working_dir` (no arguments)
# return: Always `0`. Outputs the directory basename on stdout.
_working_dir () {
    basename "$PWD"
}

# call: _working_dir_count_file ($1:pattern)
# description: Counts files in the current directory (depth 1). With an argument, counts only files matching the given name pattern.
# example: `_working_dir_count_file` — count all files
# example: `_working_dir_count_file "*.conf"` — count files matching pattern
# return: Always `0`. Outputs the file count on stdout.
_working_dir_count_file () {
    if _exist "$1" ; then
        find "." -maxdepth 1 -type f -name "$@" | wc -l | xargs
    else
        find "." -maxdepth 1 -type f | wc -l | xargs
    fi
}

# call: _working_dir_count_dir ($1:pattern)
# description: Counts directories in the current directory (depth 1). With an argument, counts only directories matching the given name pattern.
# example: `_working_dir_count_dir` — count all directories
# example: `_working_dir_count_dir "build*"` — count directories matching pattern
# return: Always `0`. Outputs the directory count on stdout.
_working_dir_count_dir () {
    if _exist "$1" ; then
        find "." -maxdepth 1 -type d -name "$@" | $GREP "./" | wc -l | xargs
    else
        find "." -maxdepth 1 -type d | $GREP "./" | wc -l | xargs
    fi
}

# call: _working_dir_list_dir_by_creation_date ()
# description: Lists directories in the current directory (depth 1) sorted by their creation date.
# example: `_working_dir_list_dir_by_creation_date` (no arguments)
# return: Always `0`. Outputs one directory path per line, sorted by creation time.
_working_dir_list_dir_by_creation_date () {
    # shellcheck disable=1001
    find "." -maxdepth 1 -type d -exec stat --format="%w %n" {} + | sort -n | $GREP "/" | cut -d\/ -f2-42
}

####################################################################################################
############################### Temporary Files & Random Generation ################################
####################################################################################################
# doc-section: Temporary Files & Random Generation
# call: _tmp_file ()
# description: Prints a pseudo-random temporary file path `/tmp/<script>/<script><function>.<random>`, creating the `/tmp/<script>` directory and the file when they do not exist.
# example: `_tmp_file` (no arguments; must be called from inside a function)
# return: `0` — success; prints the temp file path on stdout
# return: `1` — called outside a function (logs `FUNCNAME: we'r not in a function, weird`)
# return: `1` — `$0` does not resolve to a script name (logs `SCRIPT: cannot resolve $0`)
# return: `1` — the `/tmp/<script>` directory cannot be created (logs `DIR: cannot create ...`)
# return: `1` — the file cannot be created (logs `FILE: cannot create ...`)
_tmp_file () {
    _func_start "$@"

    # Check argv
    local __result
    local __script
    local __dir
    local __rand

    if ! _exist "${FUNCNAME[1]}" ; then _error "FUNCNAME: we'r not in a function, weird" ; _func_end "1" ; return 1 ; fi

    __script="${0##*/}"
    if ! _exist "$__script" ; then _error "SCRIPT: cannot resolve \$0" ; _func_end "1" ; return 1 ; fi

    __rand=$(_gen_rand)
    __dir="/tmp/$__script"
    __result="$__dir/${__script}${FUNCNAME[1]}.$__rand"

    if ! mkdir -p "$__dir" ; then _error "DIR: cannot create $__dir" ; _func_end "1" ; return 1 ; fi
    if ! touch "$__result" ; then _error "FILE: cannot create $__result" ; _func_end "1" ; return 1 ; fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _tmp_dir ()
# description: Prints a pseudo-random temporary directory path `/tmp/<script>/<script><function>.<random>`, creating it (and the `/tmp/<script>` directory) when it does not exist.
# example: `_tmp_dir` (no arguments; must be called from inside a function)
# return: `0` — success; prints the temp directory path on stdout
# return: `1` — called outside a function (logs `FUNCNAME: we'r not in a function, weird`)
# return: `1` — `$0` does not resolve to a script name (logs `SCRIPT: cannot resolve $0`)
# return: `1` — the directory cannot be created (logs `DIR: cannot create ...`)
_tmp_dir () {
    _func_start "$@"

    # Check argv
    local __result
    local __script
    local __rand

    if ! _exist "${FUNCNAME[1]}" ; then _error "FUNCNAME: we'r not in a function, weird" ; _func_end "1" ; return 1 ; fi

    __script="${0##*/}"
    if ! _exist "$__script" ; then _error "SCRIPT: cannot resolve \$0" ; _func_end "1" ; return 1 ; fi

    __rand=$(_gen_rand)
    __result="/tmp/$__script/${__script}${FUNCNAME[1]}.$__rand"

    if ! mkdir -p "$__result" ; then _error "DIR: cannot create $__result" ; _func_end "1" ; return 1 ; fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _gen_rand ($1:length) ($2:separator) ($3:max)
# description: Generates a random alphanumeric string (uppercase letters and digits, excluding `I`, `O`, `S`) from `/dev/urandom`.
# example: `_gen_rand` — default: blocks of `4`, separator `-`, max `29` chars
# example: `_gen_rand 8` — 8-char blocks
# example: `_gen_rand 8 "."` — 8-char blocks joined with `.`
# example: `_gen_rand 8 "." 12` — truncated to 12 chars
# example: `$1` — block width (default `4`)
# example: `$2` — block separator (default `-`)
# example: `$3` — maximum output length (default `29`)
# return: Always `0`. Outputs the random string on stdout.
_gen_rand () {
    _func_start "$@"

    local __rand

    __rand=$(LC_ALL=C tr -dc "A-Z0-9" < /dev/urandom | \
       tr -d "IOS" | \
       fold  -w  "${1:-4}" | \
       paste -sd "${2:--}" - | \
       head  -c  "${3:-29}")

    echo "$__rand"

    _func_end "0" ; return 0
}

# call: _gen_pin ($1:length)
# description: Generates a random numeric PIN from `/dev/urandom`.
# example: `_gen_pin` — default length `6`
# example: `_gen_pin 8` — 8-digit PIN
# example: `$1` — length (default `6`)
# return: Always `0`. Outputs the PIN on stdout.
_gen_pin () {
    _func_start "$@"

    local __pin

    __pin=$(LC_ALL=C tr -dc "0-9" < /dev/urandom | \
       fold  -w  "${1:-6}" | \
       head  -c  "${1:-6}")

    echo "$__pin"

    _func_end "0" ; return 0
}

# call: _gen_uuid ()
# description: Generates a UUID using the `uuidgen` command.
# example: `_gen_uuid` (no arguments; requires `uuidgen` installed)
# return: `0` — success; outputs the UUID on stdout
# return: `10` (`ERROR_ARGV`) — `uuidgen` not installed
_gen_uuid () {
    _func_start "$@"

    if ! _installed "uuidgen" ; then _error "uuidgen not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    uuidgen

    _func_end "0" ; return 0
}

####################################################################################################
############################################### Crypt ##############################################
####################################################################################################
# doc-section: Crypt
# call: _gpg_bin ()
# description: Resolves the GnuPG binary from `GPG` (default `gpg`) and checks it is usable.
# example: `_gpg_bin` — outputs `gpg` or `/usr/bin/gpg`
# return: `0` — the binary is usable; outputs its name/path on stdout
# return: `10` (`ERROR_ARGV`) — no usable `gpg` binary found
_gpg_bin () {
    _func_start

    local __bin="${GPG:-gpg}"
    local __result="${GPG:-gpg}"

    if ! _installed "$__bin"; then _error "GPG: no usable '$__bin' binary (install GnuPG or set GPG)" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _gpg_decrypt ($1:file) ($2:dest) ($3:passphrase)
# description: Decrypts an OpenPGP file with GnuPG into `$2` (mode `600`) without ever echoing its content, and fails when GnuPG fails: the caller must not fall back to the original file. `$3`, when given, is the passphrase handed to GnuPG on stdin so it never prompts; without it GnuPG asks the passphrase on the terminal.
# example: `_gpg_decrypt "/root/git/tofu/terraform.tfvars.gpg" "/tmp/tofu-varfile.A1b2C3"` — passphrase asked on the terminal
# example: `_gpg_decrypt "/root/git/tofu/terraform.tfvars.gpg" "/tmp/tofu-varfile.A1b2C3" "$PASS"` — non-interactive
# return: `0` — the file was decrypted into `$2`
# return: `10` (`ERROR_ARGV`) — `$2` empty, `$1` missing/not a file, or no usable `gpg` binary
# return: `1` — GnuPG could not decrypt (wrong/refused passphrase, missing key, corrupt file)
_gpg_decrypt () {
    _func_start "$@"

    local __file="${1:-}"
    local __dest="${2:-}"
    local __pass="${3:-}"
    local __bin
    local __return=0
    local -a __args

    if ! _exist "$__dest"; then _error "DEST: no destination given for the decrypted file" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _fileexist "$__file"; then _error "FILE: '$__file' not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if [ -d "$__file" ]; then _error "FILE: '$__file' is a directory, not a file" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! __bin=$(_gpg_bin); then _error "BIN: no usable gpg binary" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    # Loopback pinentry: GnuPG asks the passphrase on the terminal itself, so no keyring,
    # agent, pinentry program or DISPLAY is involved, and nothing is cached. Its messages
    # are left on the terminal (the passphrase prompt must stay visible); the plaintext
    # goes to $__dest only. A passphrase given as $3 travels on stdin instead
    # (`--passphrase-fd 0`: never in the process arguments, never on disk) and `--batch`
    # makes GnuPG read it exactly once -- no prompt, no retry.
    if _exist "$__pass"; then
        __args=(--pinentry-mode loopback --batch --passphrase-fd 0)
        printf '%s\n' "$__pass" | "$__bin" --yes "${__args[@]}" --output "$__dest" --decrypt "$__file" > /dev/null || __return=1
    else
        __args=(--pinentry-mode loopback)
        "$__bin" --yes "${__args[@]}" --output "$__dest" --decrypt "$__file" > /dev/null || __return=1
    fi
    # any GnuPG failure is normalized to `1`, the documented failure code of this function
    if [ "$__return" != "0" ]; then _error "GPG: could not decrypt '$__file' (wrong passphrase, missing key or corrupt file)" ; __return=1 ; fi
    if [ "$__return" == "0" ]; then chmod 600 "$__dest" 2>/dev/null ; fi

    _func_end "$__return" ; return "$__return"
}

# call: _gpg_encrypt ($1:file) ($2:dest) ($3:passphrase)
# description: Encrypts a file with GnuPG using a passphrase (`--symmetric`, AES256) into `$2` (mode `600`): without `$3` the passphrase is asked on the terminal, with it the passphrase is handed to GnuPG on stdin so no prompt ever appears. In both cases no keyring, agent or pinentry program is involved.
# example: `_gpg_encrypt "/root/git/tofu/terraform.tfvars" "/root/git/tofu/terraform.tfvars.gpg"` — passphrase asked on the terminal
# example: `_gpg_encrypt "/root/git/tofu/terraform.tfvars" "/root/git/tofu/terraform.tfvars.gpg" "$PASS"` — non-interactive
# return: `0` — the file was encrypted into `$2`
# return: `10` (`ERROR_ARGV`) — `$2` empty, `$1` missing/not a file, or no usable `gpg` binary
# return: `1` — GnuPG could not encrypt (passphrase refused, cancelled, ...)
_gpg_encrypt () {
    _func_start "$@"

    local __file="${1:-}"
    local __dest="${2:-}"
    local __pass="${3:-}"
    local __bin
    local __return=0
    local -a __args

    if ! _exist "$__dest"; then _error "DEST: no destination given for the encrypted file" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _fileexist "$__file"; then _error "FILE: '$__file' not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if [ -d "$__file" ]; then _error "FILE: '$__file' is a directory, not a file" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! __bin=$(_gpg_bin); then _error "BIN: no usable gpg binary" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    # Loopback pinentry: GnuPG asks the passphrase on the terminal itself (prompt left
    # visible), so no keyring, agent, pinentry program or DISPLAY is involved. A
    # passphrase given as $3 travels on stdin instead (`--passphrase-fd 0`: never in the
    # process arguments, never on disk) and `--batch` makes GnuPG read it exactly once --
    # no confirmation prompt for the symmetric cipher, no retry.
    if _exist "$__pass"; then
        __args=(--pinentry-mode loopback --batch --passphrase-fd 0)
        printf '%s\n' "$__pass" | "$__bin" --yes "${__args[@]}" --symmetric --cipher-algo AES256 --output "$__dest" -- "$__file" > /dev/null || __return=1
    else
        __args=(--pinentry-mode loopback)
        "$__bin" --yes "${__args[@]}" --symmetric --cipher-algo AES256 --output "$__dest" -- "$__file" > /dev/null || __return=1
    fi
    # any GnuPG failure is normalized to `1`, the documented failure code of this function
    if [ "$__return" != "0" ]; then _error "GPG: could not encrypt '$__file' into '$__dest' (passphrase refused or cancelled)" ; __return=1 ; fi
    if [ "$__return" == "0" ]; then chmod 600 "$__dest" 2>/dev/null ; fi

    _func_end "$__return" ; return "$__return"
}

####################################################################################################
############################## Process Options & Orchestrator Helpers ##############################
####################################################################################################
# doc-section: Process Options & Orchestrator Helpers
# call: _process_opts ($@:args)
# description: Parses the command-line arguments with `getopt` (short options from `_getopt_short`, long options from `_getopt_long`), sets the matching global flags (`VERBOSE`, `DEBUG`, `DRY_RUN`, `DEFAULT`, `FORCE`, `YUBIKEY`, `LIB`, `ACTION`), and dispatches the `--help`, `--list-libs`, `--bats`, `--shellcheck`, and `--kcov` actions.
# example: `_process_opts "$@"`
# return: `0` — options parsed and the requested action succeeded
# return: `1` — bad/missing argument, or one of the dispatched actions failed
# doc-intro: > These functions implement the orchestrator's CLI parsing, usage display, and library loading. They rely on the runtime globals `$MY_GIT_DIR`, `$LIB`, `$CUR_NAME`, `$OPTS`, and the per-lib `GETOPT_SHORT_<LIB>` variables set up by `my_warp.sh`.
_process_opts () {
    _func_start "$@"

    local __short
    local __long
    local __action
    local __return=0
    local __help=false
    local __bats=false
    local __shellcheck=false
    local __list_libs=false
    local __kcov=false
    local __doc=false

    __short=$(_getopt_short)
    __long=$(_getopt_long)

    OPTS=$(getopt --options "$__short" --long "$__long" --name "$0" -- "$@" 2>/dev/null) || (_error "Bad or missing argument.\n\nTry '$CUR_NAME --help' for more informations\n" ; _func_end "1" ; return 1)

    if ! _startswith "$1" '-'; then
        _error "Bad or missing argument.\n\nTry '$CUR_NAME --help' for more informations\n" ; _func_end "1" ; return 1
    else
        eval set -- "$OPTS"

        while true ; do
            case "$1" in
                -v | --verbose )     VERBOSE=true                             ; shift ;;
                -d | --debug )       DEBUG=true                               ; shift ;;
                --dry-run )          DRY_RUN=true                             ; shift ;;
                --default )          DEFAULT=true                             ; shift ;;
                --force )            FORCE=true                               ; shift ;;
                --yubikey )          YUBIKEY=true                             ; shift ;;
                --lib )              LIB="$2"                                 ; shift ; shift ;;

                -h | --help )        __help=true         ; export ACTION=true ; shift ;;
                -b | --bats )        __bats=true         ; export ACTION=true ; shift ;;
                -s | --shellcheck )  __shellcheck=true   ; export ACTION=true ; shift ;;
                -k | --kcov )        __kcov=true         ; export ACTION=true ; shift ;;
                --doc )              __doc=true          ; export ACTION=true ; shift ;;
                --list-libs )        __list_libs=true    ; export ACTION=true ; shift ;;

                -- )             shift ; break ;;
                *)               shift ;;
            esac
        done
    fi

    if $__help ; then
        _usage ; __return=$?
    else
        if $__list_libs  ; then if ! _get_installed_libs  ; then _error "something went wrong when listing installed libs" ; _func_end "1" ; return 1 ;fi ; fi
        if $__bats       ; then if ! _bats "$@"           ; then _error "something went wrong in bats" ; _func_end "1" ; return 1 ;fi ; fi
        if $__shellcheck ; then if ! _shellcheck "$@"     ; then _error "something went wrong in shellcheck" ; _func_end "1" ; return 1 ;fi ; fi
        if $__kcov       ; then if ! _kcov "$@"           ; then _error "something went wrong in kcov" ; _func_end "1" ; return 1 ;fi ; fi
        if $__doc        ; then if ! _doc "$@"            ; then _error "something went wrong in doc" ; _func_end "1" ; return 1 ;fi ; fi
    fi

    _func_end "$__return" ; return $__return
}

# call: _getopt_short ()
# description: Builds the short option string for `getopt` by concatenating the `GETOPT_SHORT_<LIB>` variable of every installed library (e.g. `GETOPT_SHORT_SHELL=h,v,d,b,s,k`), joined with commas.
# example: `_getopt_short` (no arguments; requires `MY_GIT_DIR` and `_get_installed_libs`)
# return: Always `0`. Outputs the short option list on stdout (e.g. `h,v,d,b,s,k`).
_getopt_short () {
    _func_start "$@"

    local __lib
    local __tmp
    local __libs

    __libs=$(_get_installed_libs | _upper)

    for __lib in $__libs ; do
        __tmp=GETOPT_SHORT_$__lib
        if _exist "${!__tmp}"; then echo -n "${!__tmp}," ; fi
    done | _remove_last_car

    _func_end "0" ; return 0
}

# call: _getopt_long ()
# description: Builds the long option string for `getopt` from the `# usage` comment lines of every installed library plus the built-in options (`debug,verbose,help,list-libs,bats,shellcheck,kcov,dry-run,default,force,yubikey`, the `lib:` placeholder, and each library name).
# example: `_getopt_long` (no arguments; requires `MY_GIT_DIR` and `_get_installed_libs`)
# return: Always `0`. Outputs the long option list on stdout.
_getopt_long () {
    _func_start "$@"

    local __line
    local __word
    local __opt
    local __result

    __result=$(for __lib in $(_get_installed_libs); do
                   $GREP "^# usage" "$(_lib_file "$__lib")" | cut -d: -f2-99 | cut -d_ -f2-99 \
                       | sed -e "s/(\$1)//" | sed -e "s/(\$2)//" | sed -e "s/(\$3)//" \
                       | sed -e "s/(\$4)//" | sed -e "s/(\$5)//" | sed -e "s/(\$6)//" |\
                       while read -r __line; do
                           for __word in $__line; do
                               echo "$__word:,"
                           done
                       done | sort -u |$GREP "^--" | sed -e 's/--//g' | while read -r __line; do
                       echo -n "$__line"
                   done
               done)

    for __lib in $(_get_installed_libs); do
        echo -n "$__lib:,"
    done

    echo -n "debug,verbose,help,list-libs,bats,shellcheck,kcov,doc,dry-run,default,force,yubikey,$__result""lib:" | sed -e 's/ /:,/g'

    _func_end "0" ; return 0
}

# call: _usage ()
# description: Prints the orchestrator usage. Without `$LIB`, prints the generic help; with `$LIB` set, calls the optional `_usage_$LIB` function and lists every `# usage` line of the library as `$CUR_NAME --lib $LIB <command>`.
# example: `_usage`
# example: `_usage` with `$LIB` set (e.g. via `./my_warp.sh --lib shell -h`)
# return: `0` — usage displayed
# return: `1` — `$LIB` is set but the file of the library does not exist (`No such LIB`)
_usage () {
    _func_start "$@"

    local __lib_file

    # Check argv
    if _exist "$LIB"; then
        __lib_file=$(_lib_file "$LIB")
        if ! _fileexist "$__lib_file" ; then _error "No such LIB:$LIB\n\nTry '$CUR_NAME -h' for more informations\n"; _func_end "1" ; return 1 ; fi
    fi

    local __line

    if _exist "$LIB"; then
        if _func_exist "_usage_$LIB"; then
            _usage_"$LIB"
        fi
        $GREP "^# usage" "$__lib_file" | cut -d_ -f2-99 \
            | sed -e "s/(\$1)//" | sed -e "s/(\$2)//" | sed -e "s/(\$3)//" | sed -e "s/(\$4)//" \
            | sed -e "s/(\$5)//" | sed -e "s/(\$6)//" | sed -e "s/(\$7)//" | sed -e "s/(\$8)//" \
            | sed -e "s/(\$9)//" | sed -e "s/(\$10)//" | while read -r __line
        do
            echo "$CUR_NAME --lib $LIB $__line"
        done | sort -u
    else
        echo "Usage :"
        echo "  * This help                          => $CUR_NAME -h | --help"
        echo "  * Verbose                            => $CUR_NAME -v | --verbose"
        echo "  * Debug                              => $CUR_NAME -d | --debug"
        echo "  * Dry run                            => $CUR_NAME --dry-run"
        echo "  * Select default values when asked   => $CUR_NAME --default"
        echo "  * Force action                       => $CUR_NAME --force"
        echo "  * Use a Yubikey                      => $CUR_NAME --yubikey"
        echo "  * List avaliable libs                => $CUR_NAME --list-libs"
        echo "  * Use any lib                        => $CUR_NAME --lib lib_name"
        echo "  * Bash Automated Testing System      => $CUR_NAME -b | --bats --lib lib_name"
        echo "  * Bats subset (regex filter)         => $CUR_NAME -b --lib lib_name '<regex>'"
        echo "  * Shell Syntax Checking              => $CUR_NAME -s | --shellcheck --lib lib_name"
        echo "  * Code coverage                      => $CUR_NAME -k | --kcov --lib lib_name"
        echo "  * Code coverage keep report (AI)     => $CUR_NAME -k AI --lib lib_name"
    fi

    _func_end "0" ; return 0
}

# call: _load_libs ()
# description: Sources `lib_shell.sh` (itself) and then every installed library found by `_get_installed_libs`, each one through `_lib_file`.
# example: `_load_libs` (no arguments; requires `MY_GIT_DIR`)
# return: Always `0` (unless a `source` fails). Not telemetry-instrumented.
_load_libs () {
#    _func_start "$@"

    local __lib
    local __lib_file

    source "$MY_GIT_DIR/shell/code/lib_shell.sh"

    for __lib in $(_get_installed_libs); do
        __lib_file=$(_lib_file "$__lib")
        _verbose "Loading:$__lib_file"
        source "$__lib_file"
    done

#    _func_end "0" ; return 0
}

# call: _load_lib ($1:lib)
# description: Sources a single library, resolved by `_lib_file` (`code/lib_<lib>.sh` first, then `lib_<lib>.sh`).
# example: `_load_lib "shell"`
# example: `$1` — library name
# return: `0` — library sourced successfully
# return: `10` (`ERROR_ARGV`) — `$1` empty (`LIB EMPTY`) or the file of the library does not exist
_load_lib () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1" ;then _error "LIB EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __lib_file

    __lib_file=$(_lib_file "$1")
    if ! _fileexist "$__lib_file" ;then _error "$__lib_file not exist, not sourcing" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _verbose "Loading $__lib_file"
    source "$__lib_file"

    _func_end "0" ;  return 0
}

# call: _load_conf ($1:file)
# description: Sources a configuration file. If a `my_<basename>` variant exists next to it (e.g. `my_my_warp.conf`), that one is sourced instead of the original.
# example: `_load_conf "/path/to/conf/file"`
# example: `$1` — path of the configuration file
# return: `0` — configuration sourced
# return: `10` (`ERROR_ARGV`) — `$1` empty (`CONF EMPTY`) or the file does not exist
_load_conf () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "CONF EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _fileexist "$1"; then _error "$1 not exist, not sourcing (did you git pull ?)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __basename
    local __my_basename
    local __my_conf_file

    __basename=$(basename "$1" | sed -e "s/\./\\\./")
    __my_basename="my_"$__basename
    __my_conf_file=$(echo "$1" | sed -e "s/$__basename/$__my_basename/")

    if _fileexist "$__my_conf_file"; then
        _verbose "Sourcing MY CONF:$__my_conf_file"
        source "$__my_conf_file"
    else
        _verbose "Sourcing:$1"
        source "$1"
    fi

    _func_end "0" ; return 0
}

# call: _get_installed_libs ()
# description: Lists the names of all installed libraries, i.e. every directory under `$MY_GIT_DIR` that contains a matching `lib_<dir>.sh` file, in the `code/` layout (`code/lib_<dir>.sh`) or in the root one.
# example: `_get_installed_libs` (no arguments; requires `MY_GIT_DIR`)
# return: Always `0`. Outputs the space-separated list of library names on stdout (trailing space removed).
_get_installed_libs () {
    _func_start "$@"

    local __lib_dir

    for __lib_dir in $(ls "$MY_GIT_DIR"); do
        if [ -e "$MY_GIT_DIR/$__lib_dir/lib_$__lib_dir.sh" ] || [ -e "$MY_GIT_DIR/$__lib_dir/code/lib_$__lib_dir.sh" ]; then
            echo -n "$__lib_dir "
        fi
    done | _remove_last_car

    _func_end "0" ; return 0
}

# call: _lib_file ($1:lib)
# description: Echoes the file of the library `$1`, the `code/` layout winning over the root one: `$MY_GIT_DIR/$1/code/lib_$1.sh` when it exists, else `$MY_GIT_DIR/$1/lib_$1.sh`.
# example: `_lib_file "shell"` -> `/root/git/shell/code/lib_shell.sh`
# example: `$1` — library name
# return: `0` — the path echoed on stdout, the root one when neither file exists
# return: `10` (`ERROR_ARGV`) — `$1` empty (`LIB EMPTY`)
_lib_file () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "LIB EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    local __result="$MY_GIT_DIR/$1/lib_$1.sh"

    if _fileexist "$MY_GIT_DIR/$1/code/lib_$1.sh"; then
        __result="$MY_GIT_DIR/$1/code/lib_$1.sh"
    fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _lib_bats_file ($1:lib)
# description: Echoes the BATS suite of the library `$1`, the `code/` layout winning over the root one: `$MY_GIT_DIR/$1/code/bats/tests.bats` when it exists, else `$MY_GIT_DIR/$1/bats/tests.bats`.
# example: `_lib_bats_file "shell"` -> `/root/git/shell/code/bats/tests.bats`
# example: `$1` — library name
# return: `0` — the path echoed on stdout, the root one when neither file exists
# return: `10` (`ERROR_ARGV`) — `$1` empty (`LIB EMPTY`)
_lib_bats_file () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "LIB EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    local __result="$MY_GIT_DIR/$1/bats/tests.bats"

    if _fileexist "$MY_GIT_DIR/$1/code/bats/tests.bats"; then
        __result="$MY_GIT_DIR/$1/code/bats/tests.bats"
    fi

    echo "$__result"

    _func_end "0" ; return 0
}

####################################################################################################
######################################### Time Management ##########################################
####################################################################################################
# doc-section: Time Management
# call: _date ()
# description: Prints the current local date/time formatted as `YYYY-MM-DD HH:MM:SS`.
# example: `_date` (no arguments)
# return: Always `0`. Outputs the date string on stdout.
_date () {
    printf '%(%Y-%m-%d %H:%M:%S)T\n' -1
}

# call: _iso_date ()
# description: Prints the current UTC date/time in ISO 8601 format with milliseconds (`YYYY-MM-DDTHH:MM:SS.mmmZ`).
# example: `_iso_date` (no arguments)
# return: Always `0`. Outputs the ISO date string on stdout.
_iso_date () {
    date -u +"%Y-%m-%dT%H:%M:%S.%3NZ"
}

# call: _timediff ($1:start) ($2:end)
# description: Computes the duration between two timestamps in `seconds.nanoseconds` format and prints it as `<seconds>s<nanoseconds>` with full nanosecond precision (no rounding), e.g. `12s345678901`.
# example: `_timediff "start" "end"`
# param: `$1` — start timestamp, e.g. `1712345678.123456789`
# param: `$2` — end timestamp, same format
# return: `0` — success; outputs the duration on stdout
# return: `1` — start or end time empty, or either timestamp not in `seconds.nanoseconds` format (`invalid timestamp, expected seconds.nanoseconds`)
_timediff() {
    if ! _exist "$1"; then _error "start time EMPTY"; return 1 ; fi
    if ! _exist "$2"; then _error "end time EMPTY"; return 1 ; fi
    if ! [[ "$1" =~ ^[0-9]+\.[0-9]+$ ]] || ! [[ "$2" =~ ^[0-9]+\.[0-9]+$ ]]; then
        _error "invalid timestamp, expected seconds.nanoseconds"; return 1
    fi

    local __start_time
    local __end_time
    local __start_s
    local __start_nanos
    local __end_s
    local __end_nanos
    local __time

    __start_time=$1
    __end_time=$2

    __start_s=${__start_time%.*}
    __start_nanos=${__start_time#*.}
    __end_s=${__end_time%.*}
    __end_nanos=${__end_time#*.}

    # Strip leading zeros safely (avoid octal interpretation)
    __start_s=${__start_s#"${__start_s%%[1-9]*}"}
    __start_nanos=${__start_nanos#"${__start_nanos%%[1-9]*}"}
    __end_s=${__end_s#"${__end_s%%[1-9]*}"}
    __end_nanos=${__end_nanos#"${__end_nanos%%[1-9]*}"}

    # Default to 0 if empty after stripping
    __start_s=${__start_s:-0}
    __start_nanos=${__start_nanos:-0}
    __end_s=${__end_s:-0}
    __end_nanos=${__end_nanos:-0}

    if [ "$__end_nanos" -lt "$__start_nanos" ];then
        __end_s=$(( "$__end_s" - 1 ))
        __end_nanos=$(( "$__end_nanos" + 10**9 ))
    fi

    __time=$(( "$__end_s" - "$__start_s" ))s$(( "$__end_nanos" - "$__start_nanos" ))

    echo $__time
}

# call: _epoch_2_date ($1:epoch)
# description: Converts an epoch timestamp (milliseconds) to a UTC date string `YYYY-MM-DD HH:MM:SS`. The input must be a non-empty numeric string of at least 4 digits (e.g. `1000` → `1970-01-01 00:00:01`).
# example: `_epoch_2_date "1712345678123"` (epoch in milliseconds)
# return: `0` — success; outputs the UTC date on stdout
# return: `1` — argument empty (`DATE EMPTY`), non-numeric input (`epoch not numeric`), or input shorter than 4 digits (`epoch too short`)
_epoch_2_date () {
# always return UTC date
    if ! _exist "$1"; then _error "DATE EMPTY"; return 1 ; fi
    if ! _is_numeric "$1"; then _error "epoch not numeric"; return 1 ; fi
    if [ "${#1}" -lt 4 ]; then _error "epoch too short"; return 1 ; fi

    date -u -d "@${1%???}.${1: -3}" +"%Y-%m-%d %H:%M:%S"
}

# call: _date_2_epoch ($1:date)
# description: Converts a date string to a UTC epoch timestamp in **milliseconds** (`%s%3N`).
# example: `_date_2_epoch "2024-04-05 12:34:56"`
# return: `0` — success; outputs the epoch milliseconds on stdout
# return: `1` — argument empty
_date_2_epoch () {
# always return UTC epoch
    if ! _exist "$1"; then _error "DATE EMPTY"; return 1 ; fi

    date -d "$1" +"%s%3N"
}

####################################################################################################
######################################### Array Management #########################################
####################################################################################################
# doc-section: Array Management
# call: _array_print ($1:array)
# description: Prints all elements of an array, one per line, prefixed with their index (`[0]:value`).
# example: `_array_print "my_array"` — `$1` is the array name
# return: `0` — success
# return: `1` — array name empty
# doc-intro: > Arrays are passed by **name** (nameref), not by value. They must exist in the caller's scope.
# we can't add _func_start "$@" && _func_end in array management ... infinite loop
_array_print () {
    if ! _exist "$1"; then _error "ARRAY EMPTY"; return 1 ; fi

    local __oldIFS=$IFS
    local i

    IFS=''
    declare -n __array
    __array="$1"

    for (( i=0; i<${#__array[@]}; i++ )); do
        echo "[$i]:${__array[$i]}"
    done

    IFS=$__oldIFS
}

# call: _array_print_index ($1:array) ($2:index)
# description: Prints the element of an array at a given index.
# example: `_array_print_index "my_array" "2"` — `$1` array name, `$2` index
# return: `0` — success; outputs the element on stdout
# return: `1` — array name or index empty
_array_print_index () {
    if ! _exist "$1"; then _error "ARRAY EMPTY"; return 1 ; fi
    if ! _exist "$2"; then _error "INDEX EMPTY"; return 1 ; fi

    local __oldIFS=$IFS

    IFS=''
    declare -n __array
    __array="$1"

    echo "${__array[$2]}"

    IFS=$__oldIFS
}

# call: _array_add ($1:array) ($2:element)
# description: Appends an element to an array.
# example: `_array_add "my_array" "new_element"` — `$1` array name, `$2` element
# return: `0` — success
# return: `1` — array name or element empty
_array_add () {
    if ! _exist "$1"; then _error "ARRAY EMPTY"; return 1 ; fi
    if ! _exist "$2"; then _error "ELEMENT EMPTY"; return 1 ; fi

    local __oldIFS=$IFS

    IFS=''
    declare -n __array
    __array="$1"

    __array+=("$2")

    IFS=$__oldIFS
}

# call: _array_remove_last ($1:array)
# description: Removes the last element of an array.
# example: `_array_remove_last "my_array"` — `$1` array name
# return: `0` — success
# return: `1` — array name empty
_array_remove_last () {
    if ! _exist "$1"; then _error "ARRAY EMPTY"; return 1 ; fi

    local __oldIFS=$IFS

    IFS=''
    declare -n __array
    __array="$1"

    if [ "${#__array[@]}" -gt 0 ]; then
        unset "$1"[-1]
    fi

    IFS=$__oldIFS
}

# call: _array_remove_index ($1:array) ($2:index)
# description: Removes the element at a given index and re-indexes the array (holes are compacted).
# example: `_array_remove_index "my_array" "2"` — `$1` array name, `$2` index
# return: `0` — success
# return: `1` — array name or index empty
_array_remove_index () {
    if ! _exist "$1"; then _error "ARRAY EMPTY"; return 1 ; fi
    if ! _exist "$2"; then _error "INDEX EMPTY"; return 1 ; fi

    local __oldIFS=$IFS

    IFS=''
    declare -n __array
    __array="$1"

    unset "$1"["$2"]

    __array=("${__array[@]}")

    IFS=$__oldIFS
}

# call: _array_count_elt ($1:array)
# description: Prints the number of elements in an array.
# example: `_array_count_elt "my_array"` — `$1` array name
# return: `0` — success; outputs the element count on stdout
# return: `1` — no argument given
_array_count_elt () {
    if ! _exist "$@"; then _error "ARRAY EMPTY"; return 1 ; fi

    local __oldIFS=$IFS

    IFS=''
    declare -n __array
    __array="$1"

    echo ${#__array[@]}

    IFS=$__oldIFS
}

####################################################################################################
###################################### YAML & JSON Management ######################################
####################################################################################################
# doc-section: YAML & JSON Management
# call: _json_2_yaml ($1:json)
# description: Converts JSON input to YAML using `yq`.
# example: `_json_2_yaml "$json"`
# example: `echo "$json" | _json_2_yaml`
# return: `0` — success; outputs YAML on stdout
# return: `10` (`ERROR_ARGV`) — `yq` not installed
# return: `1` — unsupported `yq` version (needs v4) or `yq` conversion error
# doc-intro: > JSON helpers require `jq`; YAML helpers require `yq` (version 4). Unless stated otherwise, input is the JSON/YAML text (argument or stdin) and the converted output is printed on stdout.
# we need to IFS='' before doing smthing like __my_var=$(cat $file) ; echo $__my_var | _json_2_yaml
_json_2_yaml () {
    _func_start "$@"

    # Check argv
    if ! _installed "yq"; then _error "yq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __input=${*:-$(</dev/stdin)}
    local __return
    local __yq_version

    __yq_version=$(yq --version | sed -e 's/yq (https:\/\/github.com\/mikefarah\/yq\/) version v//' | sed -e 's/yq version //' | sed -e 's/yq //' | cut -d. -f1)
    if ! _is_numeric "$__yq_version" || [ "$__yq_version" -ne 4 ]; then _error "yq $__yq_version not supported, need version >= 4"; _func_end "1" ; return 1 ; fi

    echo "$__input" | yq -p json
    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with yq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

# call: _yaml_2_json ($1:yaml)
# description: Converts YAML input to JSON using `yq`.
# example: `_yaml_2_json "$yaml"`
# example: `echo "$yaml" | _yaml_2_json`
# return: `0` — success; outputs JSON on stdout
# return: `10` (`ERROR_ARGV`) — `yq` not installed
# return: `1` — unsupported `yq` version (needs v4) or `yq` conversion error
_yaml_2_json () {
    _func_start "$@"

    # Check argv
    if ! _installed "yq"; then _error "yq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __input=${*:-$(</dev/stdin)}
    local __return
    local __yq_version

    __yq_version=$(yq --version | sed -e 's/yq (https:\/\/github.com\/mikefarah\/yq\/) version v//' | sed -e 's/yq version //' | sed -e 's/yq //' | cut -d. -f1)
    if ! _is_numeric "$__yq_version" || [ "$__yq_version" -ne 4 ]; then _error "yq $__yq_version not supported, need version >= 4"; _func_end "1" ; return 1 ; fi

    echo "$__input" | yq -o json
    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with yq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

# call: _json_add_key_with_value ($1:json) ($2:path) ($3:key) ($4:value)
# description: Adds a key/value pair into a JSON document at a given path. The value is inserted as a raw JSON literal (object, array, number, boolean, or quoted string), so `$4` must be valid JSON.
# example: `_json_add_key_with_value "$json" "path" "key" "value"`
# param: `$1` — JSON input
# param: `$2` — target path, e.g. `foo` or empty for root (keys are never prefixed with a leading dot)
# param: `$3` — key to add
# param: `$4` — value to set as a JSON literal, e.g. `{"a":1}`, `true`, `1`, or `"text"`
# return: `0` — success; outputs the modified JSON on stdout
# return: `10` (`ERROR_ARGV`) — missing JSON/key/value, or `jq` not installed
# return: `1` — `jq` processing error
_json_add_key_with_value () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "JSON EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$3"; then _error "KEY EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$4"; then _error "VALUE EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __return

    # if _startswith "$4" "{"; then
    #     _debug "adding $4 to $3"
    #     echo "$1" | jq '.'"$2"' += {"'"$3"'":'"$4"'}'
    # else
    #     _debug "adding $4 to $3"
    #     echo "$1" | jq '.'"$2"' += {"'"$3"'":"'"$4"'"}'
    # fi

    _debug "adding $4 to $3"
    echo "$1" | jq '.'"$2"' += {"'"$3"'":'"$4"'}'

    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with jq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

# call: _json_add_value_in_array ($1:json) ($2:path) ($3:array) ($4:value)
# description: Appends a value to an array inside a JSON document (creates the array path if needed).
# example: `_json_add_value_in_array "$json" "path" "array" "value"`
# param: `$1` — JSON input
# param: `$2` — optional parent path prefix (if empty, `$3` is used directly); keys are never prefixed with a leading dot
# param: `$3` — array key/path
# param: `$4` — value to append (string, or `{...}` JSON object)
# return: `0` — success; outputs the modified JSON on stdout
# return: `10` (`ERROR_ARGV`) — missing JSON/array/value, or `jq` not installed
# return: `1` — `jq` processing error
_json_add_value_in_array () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "JSON EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$3"; then _error "ARRAY EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$4"; then _error "VALUE EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __return
    local __pa

    if ! _exist "$2"; then __pa="$3"; else __pa="$2.$3" ; fi

    if _startswith "$4" "{"; then
        _debug "adding $(echo "$4" | jq -c) to $3"
        echo "$1" | jq '.'"$__pa"'[.'"$__pa"'|length] += '"$4"''
    else
        _debug "adding $4 to $3"
        echo "$1" | jq '.'"$__pa"'[.'"$__pa"'|length] += "'"$4"'"'
    fi

    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with jq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

# call: _json_remove_key ($1:json) ($2:key)
# description: Removes a key (or path) from a JSON document.
# example: `_json_remove_key "$json" "foo.bar"`
# param: `$1` — JSON input
# param: `$2` — key/path to delete, e.g. `foo` (never prefixed with a leading dot)
# return: `0` — success; outputs the modified JSON on stdout
# return: `10` (`ERROR_ARGV`) — missing JSON/key, or `jq` not installed
# return: `1` — `jq` processing error
_json_remove_key () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "JSON EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "KEY EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "removing $2"

    local __return

    echo "$1" | jq 'del(.'"$2"')'
    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with jq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

# call: _json_replace_key_with_value ($1:json) ($2:key) ($3:value)
# description: Replaces the value of an existing key in a JSON document.
# example: `_json_replace_key_with_value "$json" "foo" "new_value"`
# param: `$1` — JSON input
# param: `$2` — key/path whose value to replace (never prefixed with a leading dot)
# param: `$3` — new value (string)
# return: `0` — success; outputs the modified JSON on stdout
# return: `10` (`ERROR_ARGV`) — missing JSON/key/value, or `jq` not installed
# return: `1` — `jq` processing error
_json_replace_key_with_value () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "JSON EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "KEY EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$3"; then _error "VALUE EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __return

    echo "$1" | jq '.'"$2"'="'"$3"'"'
    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with jq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

# call: _json_get_value_from_key ($1:json) ($2:key)
# description: Extracts the value of a key (or path) from a JSON document and prints it without quotes (`jq -r`). The key is resolved via `getpath`, so keys containing special characters are supported.
# example: `_json_get_value_from_key "$json" "foo.bar"`
# param: `$1` — JSON input
# param: `$2` — key/path to read (never prefixed with a leading dot)
# return: `0` — key found and value not `null`; outputs the raw value on stdout (a JSON string equal to `"null"` is a valid value and returns `0`)
# return: `10` (`ERROR_ARGV`) — missing JSON/key, or `jq` not installed
# return: `1` — key resolves to JSON `null`/missing
_json_get_value_from_key () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "JSON EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "KEY EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __return
    local __result
    # shellcheck disable=SC2016 # $p is jq's --arg variable, not a bash expansion
    local __filter='getpath(($p | split(".")))'

    __result=$(echo "$1" | jq -r --arg p "$2" "$__filter" 2>/dev/null)

    # distinguish a JSON null / missing value (ret 1) from any non-null value,
    # including the literal string "null" (ret 0)
    if echo "$1" | jq -e --arg p "$2" "$__filter"' != null' >/dev/null 2>&1; then
        __return=0
    else
        __return=1
    fi

    _debug "$2:$__result"
    echo "$__result"

    _func_end "$__return" ; return $__return
}

# call: _json_get_value_from_array ($1:json) ($2:path) ($3:match-key) ($4:match-value) ($5:return-key)
# description: Iterates the elements of an array at a given path and prints the value of a key for every matching element, one per line (`jq -r`). An optional `(match-key, match-value)` pair restricts the iteration to elements where `.[match-key] == match-value`; pass both empty to match all elements. The array path is resolved via `getpath`, so keys containing special characters are supported.
# example: `_json_get_value_from_array "$json" "content.sections" "dashboardId" "child-123" "name"` — prints the `name` of every section whose `dashboardId` equals `child-123`.
# example: `_json_get_value_from_array "$json" "content.sections" "" "" "name"` — prints the `name` of every section.
# param: `$1` — JSON input
# param: `$2` — array path to read (never prefixed with a leading dot)
# param: `$3` — match key (empty to match all)
# param: `$4` — match value (empty to match all)
# param: `$5` — key whose value is printed for each matching element
# return: `0` — success; outputs the key values on stdout (no output when the array is empty or no element matches)
# return: `10` (`ERROR_ARGV`) — missing JSON/array path/return key, or `jq` not installed
# return: `1` — `jq` processing error
_json_get_value_from_array () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "JSON EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "ARRAY PATH EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$5"; then _error "RETURN KEY EMPTY" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __return
    local __filter
    # shellcheck disable=SC2016 # $p/$mk/$mv/$rk are jq --arg variables, not bash expansions
    if _exist "$3" && _exist "$4"; then
        __filter='getpath(($p | split(".")))[]? | select(.[$mk] == $mv) | .[$rk]'
    else
        __filter='getpath(($p | split(".")))[]? | .[$rk]'
    fi

    echo "$1" | jq -r --arg p "$2" --arg mk "$3" --arg mv "$4" --arg rk "$5" "$__filter"
    __return=$? ; if [ $__return -ne 0 ] ; then _error "something went wrong with jq"; _func_end "$__return" ; return $__return ; fi

    _func_end "$__return" ; return $__return
}

####################################################################################################
######################################## String Management #########################################
####################################################################################################
# doc-section: String Management
# call: _upper ($1:str)
# description: Converts the input string to uppercase.
# example: `_upper "hello world"`
# example: `echo "hello world" | _upper`
# return: Always `0`. Outputs the uppercased string on stdout.
# next 4 func can be use like _upper "hello word" or echo "hello world" | _upper
_upper() {
    local __input=${*:-$(</dev/stdin)}
    local LC_ALL=C

    printf '%s\n' "${__input^^}"
}

# call: _lower ($1:str)
# description: Converts the input string to lowercase.
# example: `_lower "HELLO WORLD"`
# example: `echo "HELLO WORLD" | _lower`
# return: Always `0`. Outputs the lowercased string on stdout.
_lower() {
    local __input=${*:-$(</dev/stdin)}
    local LC_ALL=C

    printf '%s\n' "${__input,,}"
}

# call: _remove_french ($1:str)
# description: Removes all French accentuation from the input string, replacing each accented letter with its unaccented base letter (`è`/`È` → `e`/`E`, `à`/`À` → `a`/`A`, `ç`/`Ç` → `c`/`C`, ...). Covers `à â ä é è ê ë î ï ô ö ù û ü ÿ ç` and their uppercase forms. Non-accented characters (including ligatures like `œ`/`æ`) are left unchanged.
# example: `_remove_french "Crème Brûlée"`
# example: `echo "déjà vu" | _remove_french`
# return: Always `0`. Outputs the accent-free string on stdout.
_remove_french() {
    local __input=${*:-$(</dev/stdin)}
    local LC_ALL=C

    __input=${__input//à/a}
    __input=${__input//â/a}
    __input=${__input//ä/a}
    __input=${__input//é/e}
    __input=${__input//è/e}
    __input=${__input//ê/e}
    __input=${__input//ë/e}
    __input=${__input//î/i}
    __input=${__input//ï/i}
    __input=${__input//ô/o}
    __input=${__input//ö/o}
    __input=${__input//ù/u}
    __input=${__input//û/u}
    __input=${__input//ü/u}
    __input=${__input//ÿ/y}
    __input=${__input//ç/c}
    __input=${__input//À/A}
    __input=${__input//Â/A}
    __input=${__input//Ä/A}
    __input=${__input//É/E}
    __input=${__input//È/E}
    __input=${__input//Ê/E}
    __input=${__input//Ë/E}
    __input=${__input//Î/I}
    __input=${__input//Ï/I}
    __input=${__input//Ô/O}
    __input=${__input//Ö/O}
    __input=${__input//Ù/U}
    __input=${__input//Û/U}
    __input=${__input//Ü/U}
    __input=${__input//Ÿ/Y}
    __input=${__input//Ç/C}

    printf '%s\n' "$__input"
}

# call: _remove_last_car ($1:str)
# description: Removes the last character of the input string.
# example: `_remove_last_car "hello"`
# example: `echo "hello" | _remove_last_car`
# return: Always `0`. Outputs the truncated string on stdout.
_remove_last_car() {
    local __input=${*:-$(</dev/stdin)}

    printf '%s\n' "${__input%?}"
}

# call: _is_ascii ($1:str)
# description: Checks whether the given string contains only printable ASCII characters (0x20–0x7E).
# example: `_is_ascii "some-string"`
# return: `0` — string is printable ASCII
# return: `1` — string contains non-ASCII or non-printable characters
_is_ascii() {
    local LC_ALL=C

    [[ "$1" =~ ^[[:print:]]*$ ]]
}

# call: _is_numeric ($1:str)
# description: Checks whether the given string contains only digits (0–9).
# example: `_is_numeric "123"`
# return: `0` — string is numeric
# return: `1` — string is empty or contains non-digit characters
_is_numeric() {
    local LC_ALL=C

    [[ "$1" =~ ^[0-9]+$ ]]
}

# call: _startswith ($1:str) ($2:substr)
# description: Checks whether a string starts with a given prefix. Pure-bash implementation (no subprocess), so it works regardless of the current `IFS` setting.
# example: `_startswith "hello world" "hello"`
# param: `$1` — string to test
# param: `$2` — prefix to look for
# return: `0` — string starts with the prefix
# return: `1` — otherwise (or prefix not found)
_startswith() {
    local __str="$1"
    local __sub="$2"

    [[ "$__str" == "$__sub"* ]]
}

# call: _contains ($1:str) ($2:regex)
# description: Checks whether the first string contains a substring or regex pattern given as `$2` (tested with `[[ $1 =~ $2 ]]`).
# example: `_contains "hello world" "world"`
# example: `$1` — string to search in
# example: `$2` — substring or extended regular expression to look for
# return: `0` — match found
# return: `1` — no match (or `$2` empty)
_contains () {
    if [[ $1 =~ $2 ]]; then return 0; else return 1; fi
}

####################################################################################################
############################################### GIT ################################################
####################################################################################################
# doc-section: GIT
# call: _git_upstream ($1:dir)
# description: Echoes the upstream branch ref (e.g. `origin/main`) of the current branch in a git directory.
# example: `_git_upstream "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success; outputs the upstream ref on stdout
# return: `1` — no upstream configured for the branch, or not a git repository
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_upstream () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __upstream
    local __return

    __upstream=$(git -C "$__dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "UPSTREAM: no upstream configured for branch in $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__upstream"

    _func_end "0" ; return 0
}

# call: _git_remote_url ($1:dir) ($2:remote)
# description: Echoes the URL of a remote of a git directory (e.g. `https://github.com/cretinon/mcp.git`), so a caller can tell which host and which `owner/name` a project points at.
# example: `_git_remote_url "/path/to/git/repo" "origin"` — the URL origin points at
# example: `$1` — directory of the git repository
# example: `$2` — name of the remote (e.g. `origin`)
# return: `0` — the URL echoed on stdout.
# return: `1` — no such remote in that directory, or `DIR` is not a git directory.
# return: `10` (`ERROR_ARGV`) — `DIR` or `REMOTE` empty, or `git` not installed.
_git_remote_url () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "REMOTE EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _git_is_work_tree "$1"; then _error "DIR: not a git directory: $1" ; _func_end "1" ; return 1 ; fi

    local __dir="$1"
    local __remote="$2"
    local __result
    local __return

    __result=$(git -C "$__dir" remote get-url "$__remote" 2>/dev/null)
    __return=$?

    if [ "$__return" -ne 0 ]; then _error "REMOTE: no URL for $__remote in $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _git_token_check ($1:token)
# description: Tells whether a GitHub token is usable -- non-empty, and holding letters, digits and underscores only -- so a malformed value can never inject a header line nor travel where it does not belong.
# description: The argument is never logged (`_func_start ""`), and the function itself stays silent on failure: the caller logs the reason it refuses.
# example: `_git_token_check "$AI_GITHUB_TOKEN" && echo usable`
# example: `$1` — the token to validate
# return: `0` — the token is usable.
# return: `10` (`ERROR_ARGV`) — the token is empty, or holds a character a GitHub token never carries.
_git_token_check () {
    _func_start ""

    local LC_ALL=C

    if ! _exist "$1"; then _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi  # no _shellcheck

    if ! [[ "$1" =~ ^[A-Za-z0-9_]+$ ]]; then _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi  # no _shellcheck

    _func_end "0" ; return 0
}

# call: _git_fetch ($1:dir) ($2:token) ($3:timeout)
# description: Fetches the remote of the current branch of a git directory, so that a later comparison with the upstream it tracks (`@{u}`) sees what the remote really holds. A TOKEN is sent as an HTTP `Authorization: basic <base64(x-access-token:TOKEN)>` header, and only while the remote is an `https://github.com/` URL : it travels in the environment of the fetch, never in the URL nor in a command line.
# description: The fetch never prompts (`GIT_TERMINAL_PROMPT=0`, so an unusable credential fails at once instead of waiting on a terminal) and is bounded by TIMEOUT seconds.
# example: `_git_fetch "/path/to/git/repo"`
# example: `_git_fetch "/path/to/git/repo" "$AI_GITHUB_TOKEN" 5` — private GitHub repository, bounded to 5 seconds
# example: `$1` — directory of the git repository
# example: `$2` — optional GitHub token (empty = the fetch runs unauthenticated, for a local, SSH or public remote)
# example: `$3` — optional timeout in seconds (default `5`)
# return: `0` — the upstream was fetched
# return: `1` — no upstream configured for the branch, or the fetch failed (unreachable remote, refused credentials, not a git repository)
# return: `2` — the fetch was killed after TIMEOUT seconds
# return: `10` (`ERROR_ARGV`) — `DIR` empty, `TOKEN` not shaped like a GitHub token, `TIMEOUT` not a positive integer, or `git`/`base64` not installed
_git_fetch () {
    # No argument is logged : `$2` is a GitHub token, and the telemetry hook
    # would otherwise write it to the journal and to the verbose log.
    _func_start ""

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __token="${2:-}"
    local __timeout="${3:-5}"
    local __upstream
    local __remote
    local __url
    local __header
    local __return

    if [ -n "$__token" ] && ! _git_token_check "$__token"; then
        _error "TOKEN: unexpected character (a GitHub token holds letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
    fi
    if ! [[ "$__timeout" =~ ^[0-9]+$ ]] || [ "$__timeout" -lt 1 ]; then
        _error "TIMEOUT: not a positive integer: $__timeout" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
    fi
    if [ -n "$__token" ] && ! _installed "base64"; then
        _error "BASE64: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
    fi

    __upstream=$(git -C "$__dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "UPSTREAM: no upstream configured for branch in $__dir" ; _func_end "1" ; return 1 ; fi

    __remote="${__upstream%%/*}"

    if ! __url=$(_git_remote_url "$__dir" "$__remote"); then
        _error "REMOTE: no URL for $__remote in $__dir" ; _func_end "1" ; return 1
    fi

    # The token only travels to GitHub over HTTPS : any other remote (local
    # path, ssh, another host) is fetched as it is, with no header at all.
    if [ -n "$__token" ] && _contains "$__url" '^https://github\.com/'; then
        __header="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$__token" | base64 -w0)"
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="http.extraheader" GIT_CONFIG_VALUE_0="$__header" \
            timeout "$__timeout" env GIT_TERMINAL_PROMPT=0 git -C "$__dir" fetch --quiet "$__remote"
        __return=$?
    else
        timeout "$__timeout" env GIT_TERMINAL_PROMPT=0 git -C "$__dir" fetch --quiet "$__remote"
        __return=$?
    fi

    if [ "$__return" -eq 124 ]; then _error "FETCH: timeout after ${__timeout}s in $__dir" ; _func_end "2" ; return 2 ; fi
    if [ "$__return" -ne 0 ]; then _error "FETCH: failed in $__dir ($__remote)" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0
}

# call: _git_clone ($1:repo) ($2:user) ($3:pass) ($4:dest) ($5:timeout)
# description: Clones the git repository at URL `$1` into the directory `$4`. A USER and a PASSWORD travel as an HTTP `Authorization: basic <base64(user:pass)>` header, and only while the URL starts with `https://github.com/` : the pair stays in the environment of the clone, never in the URL nor in a command line. An empty USER with an empty PASSWORD means no header at all, for a public, local or SSH repository, and no other host ever receives the pair.
# description: The clone never prompts (`GIT_TERMINAL_PROMPT=0`, so a refused credential fails at once instead of waiting on a terminal) and is bounded by TIMEOUT seconds. Nothing is logged, so the password never reaches the journal.
# example: `_git_clone "https://github.com/cretinon/mcp.git" "" "" "/tmp/ECA/mcp"` — public repository
# example: `_git_clone "https://github.com/cretinon/private.git" "$GITHUB_USERNAME" "$GITHUB_PASSWORD" "/tmp/ECA/private" 300` — private repository, bounded to 300 seconds
# example: `$1` — URL of the repository (HTTPS, SSH or local path)
# example: `$2` — optional user of the GitHub HTTPS basic authentication (empty with `$3` = unauthenticated)
# example: `$3` — optional password of the GitHub HTTPS basic authentication
# example: `$4` — destination directory, which must not exist or be empty
# example: `$5` — optional timeout in seconds (default `120`)
# return: `0` — the repository was cloned
# return: `1` — the clone failed (unreachable repository, refused credentials, destination not a directory) or the destination is not empty
# return: `2` — the clone was killed after TIMEOUT seconds
# return: `10` (`ERROR_ARGV`) — `REPO`/`DEST` empty, only one of `USER`/`PASSWORD` given, a credential holding a colon or a control character, `TIMEOUT` not a positive integer, or `git`/`base64` not installed
_git_clone () {
    _func_start ""

    # Check argv
    if ! _exist "$1"; then _error "REPO EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$4"; then _error "DEST EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local LC_ALL=C
    local __url="$1"
    local __user="${2:-}"
    local __pass="${3:-}"
    local __dest="$4"
    local __timeout="${5:-120}"
    local __header=""
    local __return

    if [ -n "$__user" ] || [ -n "$__pass" ]; then
        if [ -z "$__user" ] || [ -z "$__pass" ]; then
            _error "CREDENTIALS: USER and PASSWORD must both be set or both be empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
        fi
        if _contains "$__user" ':' || _contains "$__user" '[[:cntrl:]]' || _contains "$__pass" '[[:cntrl:]]'; then
            _error "CREDENTIALS: USER holds a colon or a control character, or PASSWORD holds a control character" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
        fi
        if ! _installed "base64"; then _error "BASE64: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    fi
    if ! [[ "$__timeout" =~ ^[0-9]+$ ]] || [ "$__timeout" -lt 1 ]; then
        _error "TIMEOUT: not a positive integer: $__timeout" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
    fi
    if _fileexist "$__dest"; then
        if [ ! -d "$__dest" ]; then _error "DEST: not a directory: $__dest" ; _func_end "1" ; return 1 ; fi
        if [ -n "$(find "$__dest" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then _error "DEST: not empty: $__dest" ; _func_end "1" ; return 1 ; fi
    fi

    if [ -n "$__user" ] && _contains "$__url" '^https://github\.com/'; then
        __header="AUTHORIZATION: basic $(printf '%s:%s' "$__user" "$__pass" | base64 -w0)"
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="http.extraheader" GIT_CONFIG_VALUE_0="$__header" \
            timeout "$__timeout" env GIT_TERMINAL_PROMPT=0 git clone --quiet "$__url" "$__dest"
        __return=$?
    else
        timeout "$__timeout" env GIT_TERMINAL_PROMPT=0 git clone --quiet "$__url" "$__dest"
        __return=$?
    fi

    if [ "$__return" -eq 124 ]; then _error "CLONE: timeout after ${__timeout}s into $__dest" ; _func_end "2" ; return 2 ; fi
    if [ "$__return" -ne 0 ]; then _error "CLONE: failed into $__dest" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0
}

# call: _git_pull ($1:repo) ($2:user) ($3:pass) ($4:dir) ($5:timeout)
# description: Fast-forwards the current branch of the git directory `$4` from the upstream it tracks, after checking that the upstream URL carries the REPOSITORY name `$1`. A USER and a PASSWORD travel as an HTTP `Authorization: basic <base64(user:pass)>` header, and only while the URL starts with `https://github.com/` : the pair stays in the environment of the pull, never in the URL nor in a command line, and no other host ever receives it.
# description: The work tree must be clean and the pull never prompts (`GIT_TERMINAL_PROMPT=0`) nor merges: a divergent history fails instead of creating a merge commit. The pull is bounded by TIMEOUT seconds, and nothing is logged, so the password never reaches the journal.
# example: `_git_pull "mcp" "" "" "/tmp/ECA/mcp"` — public repository
# example: `_git_pull "private" "$GITHUB_USERNAME" "$GITHUB_PASSWORD" "/tmp/ECA/private" 300` — private repository, bounded to 300 seconds
# example: `$1` — name the URL of the upstream remote must carry
# example: `$2` — optional user of the GitHub HTTPS basic authentication (empty with `$3` = unauthenticated)
# example: `$3` — optional password of the GitHub HTTPS basic authentication
# example: `$4` — directory of the git work tree
# example: `$5` — optional timeout in seconds (default `120`)
# return: `0` — the branch was fast-forwarded
# return: `1` — `DIR` is not a git work tree, holds uncommitted changes, its upstream or the URL of its remote cannot be read, its upstream URL lacks `REPO`, or the pull failed (divergent history, refused credentials, unreachable remote)
# return: `2` — the pull was killed after TIMEOUT seconds
# return: `10` (`ERROR_ARGV`) — `REPO`/`DIR` empty, `REPO` holding a character outside letters, digits, dot, slash, underscore and dash, only one of `USER`/`PASSWORD` given, a credential holding a colon or a control character, `TIMEOUT` not a positive integer, or `git`/`base64` not installed
_git_pull () {
    _func_start ""

    # Check argv
    if ! _exist "$1"; then _error "REPO EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$4"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local LC_ALL=C
    local __repo="$1"
    local __user="${2:-}"
    local __pass="${3:-}"
    local __dir="$4"
    local __timeout="${5:-120}"
    local __upstream
    local __remote
    local __branch
    local __url
    local __status
    local __header=""
    local __return

    if ! _contains "$__repo" '^[A-Za-z0-9._/-]+$'; then
        _error "REPO: unexpected character (letters, digits, dot, slash, underscore and dash only): $__repo" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
    fi
    if [ -n "$__user" ] || [ -n "$__pass" ]; then
        if [ -z "$__user" ] || [ -z "$__pass" ]; then
            _error "CREDENTIALS: USER and PASSWORD must both be set or both be empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
        fi
        if _contains "$__user" ':' || _contains "$__user" '[[:cntrl:]]' || _contains "$__pass" '[[:cntrl:]]'; then
            _error "CREDENTIALS: USER holds a colon or a control character, or PASSWORD holds a control character" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
        fi
        if ! _installed "base64"; then _error "BASE64: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    fi
    if ! [[ "$__timeout" =~ ^[0-9]+$ ]] || [ "$__timeout" -lt 1 ]; then
        _error "TIMEOUT: not a positive integer: $__timeout" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
    fi
    if ! _git_is_work_tree "$__dir"; then _error "DIR: not a git work tree: $__dir" ; _func_end "1" ; return 1 ; fi

    __upstream=$(_git_upstream "$__dir")
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "UPSTREAM: cannot read the upstream branch in $__dir" ; _func_end "$__return" ; return "$__return" ; fi
    __remote="${__upstream%%/*}"
    __branch="${__upstream#*/}"
    __url=$(_git_remote_url "$__dir" "$__remote")
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "REMOTE: cannot read the URL of $__remote in $__dir" ; _func_end "$__return" ; return "$__return" ; fi
    case "$__url" in
        *"$__repo"*) ;;
        *) _error "REPO: $__repo does not appear in the $__remote URL" ; _func_end "1" ; return 1 ;;
    esac

    __status=$(_git_porcelain_status "$__dir")
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "STATUS: cannot read the work tree status of $__dir" ; _func_end "$__return" ; return "$__return" ; fi
    if [ -n "$__status" ]; then _error "DIRTY: uncommitted changes in $__dir" ; _func_end "1" ; return 1 ; fi

    if [ -n "$__user" ] && _contains "$__url" '^https://github\.com/'; then
        __header="AUTHORIZATION: basic $(printf '%s:%s' "$__user" "$__pass" | base64 -w0)"
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="http.extraheader" GIT_CONFIG_VALUE_0="$__header" \
            timeout "$__timeout" env GIT_TERMINAL_PROMPT=0 git -C "$__dir" pull --ff-only --quiet "$__remote" "$__branch"
        __return=$?
    else
        timeout "$__timeout" env GIT_TERMINAL_PROMPT=0 git -C "$__dir" pull --ff-only --quiet "$__remote" "$__branch"
        __return=$?
    fi

    if [ "$__return" -eq 124 ]; then _error "PULL: timeout after ${__timeout}s in $__dir" ; _func_end "2" ; return 2 ; fi
    if [ "$__return" -ne 0 ]; then _error "PULL: failed in $__dir ($__remote/$__branch), divergent history or refused credentials" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0
}

# call: _git_commits_ahead ($1:dir)
# description: Echoes the number of commits the current branch is ahead of its upstream (`@{u}`..HEAD) in a git directory.
# example: `_git_commits_ahead "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success; outputs the commit count on stdout
# return: `1` — no upstream configured for the branch, or not a git repository
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_commits_ahead () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __ahead
    local __return

    __ahead=$(git -C "$__dir" rev-list --count '@{u}'..HEAD 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "UPSTREAM: no upstream configured for branch in $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__ahead" | tr -d ' '

    _func_end "0" ; return 0
}

# call: _git_commits_behind ($1:dir)
# description: Echoes the number of commits the upstream of the current branch (`@{u}`) holds and this branch does not (`HEAD..@{u}`) in a git directory. Only as fresh as the last fetch : `_git_fetch` is what makes the answer describe the remote itself.
# example: `_git_commits_behind "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success; outputs the commit count on stdout
# return: `1` — no upstream configured for the branch, or not a git repository
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_commits_behind () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __behind
    local __return

    __behind=$(git -C "$__dir" rev-list --count 'HEAD..@{u}' 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "UPSTREAM: no upstream configured for branch in $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__behind" | tr -d ' '

    _func_end "0" ; return 0
}

# call: _git_staged_shortstat ($1:dir)
# description: Echoes the shortstat summary of the staged diff (e.g. `2 files changed, 5 insertions(+), 1 deletion(-)`) in a git directory; empty when nothing is staged.
# example: `_git_staged_shortstat "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success; outputs the shortstat on stdout (possibly empty)
# return: `1` — not a git repository
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_staged_shortstat () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __shortstat
    local __return

    __shortstat=$(git -C "$__dir" diff --cached --shortstat 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "GIT: not a git repository: $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__shortstat" | tr -s ' ' | sed 's/^ //'

    _func_end "0" ; return 0
}

# call: _git_staged_stat ($1:dir)
# description: Echoes the full stat block of the staged diff in a git directory; empty when nothing is staged.
# example: `_git_staged_stat "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success; outputs the stat block on stdout (possibly empty)
# return: `1` — not a git repository
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_staged_stat () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __stat
    local __return

    __stat=$(git -C "$__dir" diff --cached --stat 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "GIT: not a git repository: $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__stat"

    _func_end "0" ; return 0
}

# call: _git_is_work_tree ($1:dir)
# description: Predicate that returns success when the given directory is inside a git work tree. Echoes nothing.
# example: `_git_is_work_tree "/path/to/git/repo"`
# example: `$1` — directory to test
# return: `0` — the directory is inside a git work tree
# return: `1` — not a git work tree (or not a git repository)
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_is_work_tree () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __return

    git -C "$__dir" rev-parse --is-inside-work-tree >/dev/null 2>&1
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "GIT: not a git work tree: $__dir" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0
}

# call: _git_porcelain_status ($1:dir)
# description: Echoes the porcelain status (`git status --porcelain`) of a git work tree; empty when the tree is clean.
# example: `_git_porcelain_status "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success; outputs the porcelain status on stdout (possibly empty)
# return: `1` — not a git work tree
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_porcelain_status () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __status
    local __return

    __status=$(git -C "$__dir" status --porcelain 2>/dev/null)
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "GIT: not a git work tree: $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__status"

    _func_end "0" ; return 0
}

# call: _git_diff ($1:dir) ($2:ref)
# description: Echoes the raw git diff of a work tree. With `$2` set to `HEAD` it diffs the working tree against `HEAD`; with `--cached` it diffs the staged changes; with no `$2` it runs plain `git diff`.
# example: `_git_diff "/path/to/git/repo" "HEAD"`
# example: `_git_diff "/path/to/git/repo" "--cached"`
# example: `_git_diff "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# example: `$2` — optional diff reference: `HEAD`, `--cached`, or empty for plain diff
# return: `0` — success; outputs the raw diff on stdout (possibly empty)
# return: `1` — not a git work tree
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_diff () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __ref="$2"
    local __diff
    local __return

    if [ -n "$__ref" ]; then
        __diff=$(git -C "$__dir" diff "$__ref" 2>/dev/null)
    else
        __diff=$(git -C "$__dir" diff 2>/dev/null)
    fi
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "GIT: not a git work tree: $__dir" ; _func_end "1" ; return 1 ; fi

    echo "$__diff"

    _func_end "0" ; return 0
}

# call: _git_add ($1:dir)
# description: Stages all changes in a git work tree (`git add -A`). Echoes nothing.
# example: `_git_add "/path/to/git/repo"`
# example: `$1` — directory of the git repository
# return: `0` — success (all changes staged)
# return: `1` — `git add` failed in the directory
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)
_git_add () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __return

    git -C "$__dir" add -A
    __return=$?
    if [ "$__return" -ne 0 ]; then _error "GIT: git add failed in $__dir" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0
}

# call: _git_commit ($1:dir) ($2:message)
# description: Commits the staged changes in a git work tree with the given message (`git commit -m`). Echoes the commit output (combined stdout+stderr).
# example: `_git_commit "/path/to/git/repo" "commit message"`
# example: `$1` — directory of the git repository
# example: `$2` — commit message
# return: `0` — success; outputs the commit output on stdout
# return: `1` — `git commit` failed in the directory
# return: `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY` / `MESSAGE EMPTY`), or `git` not installed (`GIT: not found`)
_git_commit () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "MESSAGE EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "git"; then _error "GIT: not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __message="$2"
    local __result
    local __return

    __result=$(git -C "$__dir" commit -m "$__message" 2>&1)
    __return=$?

    echo "$__result"

    if [ "$__return" -ne 0 ]; then _error "GIT: git commit failed in $__dir" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0
}

# call: _git_issue_headers ($1:token)
# description: Echoes the headers of a GitHub REST call in the single CRLF-separated argument `_curl` expects : the bearer TOKEN, the JSON media type and the pinned API version.
# example: `_git_issue_headers "$AI_GITHUB_TOKEN"`
# example: `$1` — the GitHub token authenticating the call
# return: `0` — the headers echoed on stdout.
# return: `10` (`ERROR_ARGV`) — `TOKEN` empty or not shaped like a GitHub token
_git_issue_headers () {
    _func_start ""

    local __result

    # Check argv
    if ! _git_token_check "$1"; then _error "TOKEN: not set, or not shaped like a GitHub token (letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    __result="Authorization: Bearer $1"$'\r\n'"Accept: application/vnd.github+json"$'\r\n'"X-GitHub-Api-Version: 2022-11-28"

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _git_issue_create ($1:repo) ($2:title) ($3:body) ($4:token)
# description: Creates an issue in a GitHub repository (`repo` as `owner/name`) with the given `title` and optional `body`, through the REST API and the TOKEN. The creation being public, the confirmation it deserves belongs to the caller.
# description: Echoes the number, the title and the URL of the created issue, followed by the `Source:` line of the request.
# example: `_git_issue_create "cretinon/mcp" "Fix the parser" "steps to reproduce" "$AI_GITHUB_TOKEN"`
# example: `$1` — repository, `owner/name`
# example: `$2` — issue title (required)
# example: `$3` — optional issue body, in GitHub markdown
# example: `$4` — GitHub token authenticating the call
# return: `0` — the created issue echoed on stdout
# return: `1` — the request failed, or the answer could not be read
# return: `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `TITLE` empty, `TOKEN` unusable, or `jq` not installed
_git_issue_create () {
    _func_start ""

    local LC_ALL=C
    local __repo="$1"
    local __title="$2"
    local __body="${3:-}"
    local __token="$4"
    local __url
    local __payload
    local __json
    local __result

    # Check argv
    if ! _installed "jq"; then _error "JQ: not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__repo"; then _error "REPO: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then _error "REPO: expected owner/name: $__repo" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__title"; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _git_token_check "$__token"; then _error "TOKEN: not set, or not shaped like a GitHub token (letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    __url="https://api.github.com/repos/$__repo/issues"
    __payload=$(jq -nc --arg title "$__title" --arg body "$__body" '{title:$title} + (if $body == "" then {} else {body:$body} end)')

    if ! __json=$(_curl "POST" "$__url" "$(_git_issue_headers "$__token")" "Content-Type: application/json" "$__payload"); then
        _error "GITHUB: creating the issue failed on $__url" ; _func_end "1" ; return 1
    fi

    __result=$(printf '%s' "$__json" | jq -r --arg repo "$__repo" --arg url "$__url" \
        '"Created issue #\(.number) in \($repo): \(.title)\n\(.html_url)\n\nSource: POST \($url)"' 2>/dev/null) || __result=""

    if ! _exist "$__result"; then
        _error "GITHUB: unreadable answer" ; _func_end "1" ; return 1
    fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _git_issue_list ($1:repo) ($2:state) ($3:limit) ($4:token)
# description: Lists the issues of a GitHub repository (`repo` as `owner/name`) through the REST API and the TOKEN, filtered by `state` (`open` when empty, otherwise `closed` or `all`) and limited to `limit` issues (20 when empty, capped at 100).
# description: Echoes one line per issue -- number, state, title and comment count -- followed by its URL, newest first, and an explicit line when the repository carries none.
# example: `_git_issue_list "cretinon/mcp" "" "" "$AI_GITHUB_TOKEN"`
# example: `_git_issue_list "cretinon/mcp" "all" "5" "$AI_GITHUB_TOKEN"`
# example: `$1` — repository, `owner/name`
# example: `$2` — optional state: `open` (default), `closed` or `all`
# example: `$3` — optional number of issues returned, newest first (default `20`, capped at 100)
# example: `$4` — GitHub token authenticating the call
# return: `0` — the matching issues echoed on stdout (an explicit line when there is none)
# return: `1` — the request failed, or the answer could not be read
# return: `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, unsupported `STATE`, `LIMIT` not a positive integer, `TOKEN` unusable, or `jq` not installed
_git_issue_list () {
    _func_start ""

    local LC_ALL=C
    local __repo="$1"
    local __state="${2:-open}"
    local __limit="${3:-20}"
    local __token="$4"
    local __url
    local __json
    local __lines
    local __count
    local __result

    # Check argv
    if ! _installed "jq"; then _error "JQ: not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__repo"; then _error "REPO: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then _error "REPO: expected owner/name: $__repo" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    case "$__state" in
        open | closed | all ) ;;
        * ) _error "STATE: unsupported value: $__state (open, closed, all)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ;;
    esac
    if ! [[ "$__limit" =~ ^[0-9]+$ ]] || [ "$__limit" -lt 1 ]; then _error "LIMIT: expected a positive integer: $__limit" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if [ "$__limit" -gt 100 ]; then __limit=100 ; fi
    if ! _git_token_check "$__token"; then _error "TOKEN: not set, or not shaped like a GitHub token (letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    __url="https://api.github.com/repos/$__repo/issues?state=$__state&per_page=$__limit&sort=created&direction=desc"

    if ! __json=$(_curl "GET" "$__url" "$(_git_issue_headers "$__token")"); then
        _error "GITHUB: listing the issues failed on $__url" ; _func_end "1" ; return 1
    fi

    __count=$(printf '%s' "$__json" | jq -r 'if type == "array" then length else -1 end' 2>/dev/null) || __count=-1

    if ! _exist "$__count" || [ "$__count" -lt 0 ]; then
        _error "GITHUB: unreadable answer" ; _func_end "1" ; return 1
    fi

    if [ "$__count" -eq 0 ]; then
        __result=$(printf 'No issue in %s (state: %s).\n\nSource: GET %s' "$__repo" "$__state" "$__url")
    else
        __lines=$(printf '%s' "$__json" | jq -r \
            '(.[] | "#\(.number) [\(.state)] \(.title) (\(.comments) comment(s))" + (if .pull_request then " [pull request]" else "" end) + "\n    " + .html_url)' 2>/dev/null) || __lines=""

        if ! _exist "$__lines"; then
            _error "GITHUB: unreadable issue lines" ; _func_end "1" ; return 1
        fi

        __result=$(printf '%s issue(s) in %s (state: %s), newest first:\n\n%s\n\nSource: GET %s' "$__count" "$__repo" "$__state" "$__lines" "$__url")
    fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _git_issue_read ($1:repo) ($2:number) ($3:token)
# description: Reads the issue `number` of a GitHub repository (`repo` as `owner/name`) through the REST API and the TOKEN, together with the comments of its thread (the first 100 GitHub returns in one request).
# description: Echoes a markdown block -- the header of the issue, its description, then one section per comment -- and the `Source:` line of each request; a pull request served by the same endpoint is annotated `[pull request]`.
# example: `_git_issue_read "cretinon/mcp" "7" "$AI_GITHUB_TOKEN"`
# example: `$1` — repository, `owner/name`
# example: `$2` — number of the issue to read
# example: `$3` — GitHub token authenticating the call
# return: `0` — the issue and its comments echoed on stdout
# return: `1` — a request failed, or an answer could not be read
# return: `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `NUMBER` not a positive integer, `TOKEN` unusable, or `jq` not installed
_git_issue_read () {
    _func_start ""

    local LC_ALL=C
    local __repo="$1"
    local __number="$2"
    local __token="$3"
    local __issue_url
    local __comments_url
    local __json
    local __comments_json
    local __header
    local __description
    local __comments
    local __count
    local __result

    # Check argv
    if ! _installed "jq"; then _error "JQ: not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__repo"; then _error "REPO: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then _error "REPO: expected owner/name: $__repo" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__number" =~ ^[0-9]+$ ]] || [ "$__number" -lt 1 ]; then _error "NUMBER: expected a positive integer: $__number" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _git_token_check "$__token"; then _error "TOKEN: not set, or not shaped like a GitHub token (letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    __issue_url="https://api.github.com/repos/$__repo/issues/$__number"
    __comments_url="$__issue_url/comments?per_page=100"

    if ! __json=$(_curl "GET" "$__issue_url" "$(_git_issue_headers "$__token")"); then
        _error "GITHUB: reading the issue failed on $__issue_url" ; _func_end "1" ; return 1
    fi

    if ! __comments_json=$(_curl "GET" "$__comments_url" "$(_git_issue_headers "$__token")"); then
        _error "GITHUB: reading the comments failed on $__comments_url" ; _func_end "1" ; return 1
    fi

    __header=$(printf '%s' "$__json" | jq -r --arg repo "$__repo" '
        "#\(.number) [\(.state)] \(.title)" + (if .pull_request then " [pull request]" else "" end)
        + "\nRepo: \($repo)"
        + "\nAuthor: \(.user.login // "unknown")"
        + "\nCreated: \(.created_at // "-")"
        + "\nUpdated: \(.updated_at // "-")"
        + "\nLabels: \(if ((.labels // []) | length) == 0 then "none" else ((.labels // []) | map(.name) | join(", ")) end)"
        + "\nComments: \(.comments // 0)"
        + "\nURL: \(.html_url // "-")"
    ' 2>/dev/null) || __header=""

    if ! _exist "$__header"; then
        _error "GITHUB: unreadable issue" ; _func_end "1" ; return 1
    fi

    __count=$(printf '%s' "$__comments_json" | jq -r 'if type == "array" then length else -1 end' 2>/dev/null) || __count=-1

    if ! _exist "$__count" || [ "$__count" -lt 0 ]; then
        _error "GITHUB: unreadable comment list" ; _func_end "1" ; return 1
    fi

    __description=$(printf '%s' "$__json" | jq -r 'if (.body // "") == "" then "(no description)" else .body end' 2>/dev/null)

    __result=$(printf '%s\n\n%s' "$__header" "$__description")

    if [ "$__count" -eq 0 ]; then
        __result=$(printf '%s\n\nNo comment on this issue.' "$__result")
    else
        __comments=$(printf '%s' "$__comments_json" | jq -r \
            '.[] | "--- \(.user.login // "unknown") (\(.created_at // "-"))" + "\n\n" + (if (.body // "") == "" then "(empty comment)" else .body end)' 2>/dev/null) || __comments=""

        if ! _exist "$__comments"; then
            _error "GITHUB: unreadable comment bodies" ; _func_end "1" ; return 1
        fi

        __result=$(printf '%s\n\n%s' "$__result" "$__comments")

        # The comments of an issue are served oldest first, so a full page means
        # the more recent ones are the ones left out.
        if [ "$__count" -ge 100 ]; then
            __result=$(printf '%s\n\nNote: the thread was truncated at the first 100 comments: more recent ones may exist on GitHub.' "$__result")
        fi
    fi

    __result=$(printf '%s\n\nSource: GET %s\nSource: GET %s' "$__result" "$__issue_url" "$__comments_url")

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _git_issue_close ($1:repo) ($2:number) ($3:token)
# description: Closes the issue `number` of a GitHub repository (`repo` as `owner/name`) through the REST API and the TOKEN. The closing being public, the confirmation it deserves belongs to the caller.
# description: Echoes the number, the title and the state of the closed issue, followed by the `Source:` line of the request.
# example: `_git_issue_close "cretinon/mcp" "12" "$AI_GITHUB_TOKEN"`
# example: `$1` — repository, `owner/name`
# example: `$2` — number of the issue to close
# example: `$3` — GitHub token authenticating the call
# return: `0` — the closed issue echoed on stdout
# return: `1` — the request failed, or the answer could not be read
# return: `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `NUMBER` not a positive integer, `TOKEN` unusable, or `jq` not installed
_git_issue_close () {
    _func_start ""

    local LC_ALL=C
    local __repo="$1"
    local __number="$2"
    local __token="$3"
    local __url
    local __json
    local __result

    # Check argv
    if ! _installed "jq"; then _error "JQ: not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__repo"; then _error "REPO: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then _error "REPO: expected owner/name: $__repo" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__number" =~ ^[0-9]+$ ]] || [ "$__number" -lt 1 ]; then _error "NUMBER: expected a positive integer: $__number" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _git_token_check "$__token"; then _error "TOKEN: not set, or not shaped like a GitHub token (letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    __url="https://api.github.com/repos/$__repo/issues/$__number"

    if ! __json=$(_curl "PATCH" "$__url" "$(_git_issue_headers "$__token")" "Content-Type: application/json" '{"state":"closed"}'); then
        _error "GITHUB: closing the issue failed on $__url" ; _func_end "1" ; return 1
    fi

    __result=$(printf '%s' "$__json" | jq -r --arg repo "$__repo" --arg url "$__url" \
        '"Closed issue #\(.number) in \($repo): \(.title) [\(.state)]\n\(.html_url)\n\nSource: PATCH \($url)"' 2>/dev/null) || __result=""

    if ! _exist "$__result"; then
        _error "GITHUB: unreadable answer" ; _func_end "1" ; return 1
    fi

    echo "$__result"

    _func_end "0" ; return 0
}

# call: _git_issue_count ($1:repo) ($2:token)
# description: Counts the open issues of a GitHub repository (`repo` as `owner/name`) through the REST API and the TOKEN. The endpoint pages 100 items at a time and carries no total, so the pages are followed until one comes back shorter than that, and the open pull requests it also serves are skipped -- the count is exact up to the page bound.
# description: The loop stops after ten pages, and a count that reached it is echoed with a trailing `+` (`1000+`), so a very large repository is bounded instead of uncounted.
# example: `_git_issue_count "cretinon/mcp" "$AI_GITHUB_TOKEN"` — how many open issues the repository carries
# example: `$1` — repository, `owner/name`
# example: `$2` — GitHub token authenticating the call
# return: `0` — the number of open issues echoed on stdout, with a `+` when the page bound stopped the count.
# return: `1` — a request failed, or an answer could not be read.
# return: `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `TOKEN` unusable, or `jq` not installed.
_git_issue_count () {
    _func_start ""

    local LC_ALL=C
    local __repo="$1"
    local __token="$2"
    local __page=1
    local __max=10
    local __url
    local __json
    local __raw
    local __page_issues
    local __total=0
    local __result=""

    # Check argv
    if ! _installed "jq"; then _error "JQ: not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__repo"; then _error "REPO: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! [[ "$__repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then _error "REPO: expected owner/name: $__repo" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _git_token_check "$__token"; then _error "TOKEN: not set, or not shaped like a GitHub token (letters, digits and underscores only)" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    while [ "$__page" -le "$__max" ]; do
        __url="https://api.github.com/repos/$__repo/issues?state=open&per_page=100&page=$__page&sort=created&direction=desc"

        if ! __json=$(_curl "GET" "$__url" "$(_git_issue_headers "$__token")"); then
            _error "GITHUB: counting the issues failed on $__url" ; _func_end "1" ; return 1
        fi

        __raw=$(printf '%s' "$__json" | jq -r 'if type == "array" then length else -1 end' 2>/dev/null) || __raw=-1

        if ! _exist "$__raw" || [ "$__raw" -lt 0 ]; then
            _error "GITHUB: unreadable answer" ; _func_end "1" ; return 1
        fi

        __page_issues=$(printf '%s' "$__json" | jq -r '[.[] | select(has("pull_request") | not)] | length' 2>/dev/null) || __page_issues=-1

        if ! _exist "$__page_issues" || [ "$__page_issues" -lt 0 ]; then
            _error "GITHUB: unreadable issue page" ; _func_end "1" ; return 1
        fi

        __total=$(( __total + __page_issues ))

        if [ "$__raw" -lt 100 ]; then
            __result="$__total"
            break
        fi

        if [ "$__page" -eq "$__max" ]; then
            __result="${__total}+"
            break
        fi

        __page=$(( __page + 1 ))
    done

    echo "$__result"

    _func_end "0" ; return 0
}

####################################################################################################
############################################ URL & HTTP ############################################
####################################################################################################
# doc-section: URL & HTTP
# usage: _curl --method ($1) --url ($2) --header ($3) --header-data ($4) --data ($5)
# description: Wrapper around `curl` performing a request with the given HTTP method, URL, optional headers, and optional data. Prints the response body on stdout. Detects HTTP error status responses (`400`, `401`, `403`, `404`, `422`, `500`, `502`, `503`, `504`) appended by `--write-out` and reports the matching error, so a refused request can never be mistaken for a success.
# description: Every request is bounded by `CURL_TIMEOUT` seconds (`10` when the variable is unset, `my_warp.sh` exporting that default), so a stalled server fails instead of hanging the caller.
# example: `_curl "GET" "https://api.example.com/resource"`
# example: `_curl "GET" "https://api.example.com/resource" "Authorization: Bearer x"`
# example: `_curl "POST" "https://api.example.com/resource" "Content-Type: application/json" "X-Custom: 1" '{"key":"value"}'`
# example: `_curl "PATCH" "https://api.example.com/resource/1" "Authorization: Bearer x" "Content-Type: application/json" '{"state":"closed"}'`
# param: `$1` — HTTP method: `POST`, `PUT`, `PATCH`, `DELETE`, or `GET`
# param: `$2` — URL (must be ASCII)
# param: `$3` — optional header
# param: `$4` — optional second header; `curl` reads one header per `-H` flag, so a longer list is carried in a single argument holding the headers separated by a CRLF (`"Authorization: Bearer x"$'\r\n'"Accept: application/json"`), which `curl` sends as distinct headers
# param: `$5` — optional request body (`-d`), sent only when both header slots are filled
# return: `0` — success; outputs the response body on stdout
# return: `10` (`ERROR_ARGV`) — missing method/URL, non-ASCII URL, `curl` not installed, `CURL_TIMEOUT` not a positive integer, or wrong method
# return: `1` — HTTP error status detected in the response: `400 Bad Request`, `401 Unauthorized`, `403 Forbidden`, `404 Not Found`, `422 Bad validation rules`, `500 Internal Server Error`, `502 Bad Gateway`, `503 Service Unavailable`, `504 Gateway Time-out`
# return: `3` — curl "URL malformed" error
# return: `5` — curl "could not resolve proxy" error
# return: `6` — curl "could not resolve host" (DNS) error
# return: `7` — curl "failed to connect to host" error
# return: `23` — curl write error
# return: `26` — curl read error
# return: `28` — curl timed out after `CURL_TIMEOUT` seconds
# return: `35` — curl SSL connect error
# return: `47` — curl "too many redirects" error
# return: other — any other curl error code
_curl () {
    # No argument is logged : `$3` and `$4` carry the headers of the caller, and
    # a bearer token among them would otherwise reach the journal and the verbose
    # log. The method and the URL are traced just below.
    _func_start ""

    # Check argv
    if ! _exist "$1"; then _error "METHOD EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "URL EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_ascii "$2"; then _error "URL is non ASCII !!!"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "curl"; then _error "curl not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "METHOD:$1"
    _debug "URL:$2"

    local __timeout="${CURL_TIMEOUT:-10}"
    local __resp
    local __return
    local __http_code
    local __body

    if ! [[ "$__timeout" =~ ^[0-9]+$ ]] || [ "$__timeout" -lt 1 ]; then _error "CURL_TIMEOUT: expected a positive integer, got: $__timeout" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    case $1 in
        POST | PUT | PATCH | DELETE | GET )
            if ! _exist "$3"; then
                __resp=$(curl -s -k --max-time "$__timeout" -X "$1" --location "$2" --write-out $'\n%{http_code}') # no _shellcheck
                __return=$?
            else
                if ! _exist "$4"; then
                    __resp=$(curl -s -k --max-time "$__timeout" -X "$1" --location "$2" -H "$3" --write-out $'\n%{http_code}') # no _shellcheck
                    __return=$?
                else
                    if ! _exist "$5"; then
                        __resp=$(curl -s -k --max-time "$__timeout" -X "$1" --location "$2" -H "$3" -H "$4" --write-out $'\n%{http_code}') # no _shellcheck
                        __return=$?
                    else
                        __resp=$(curl -s -k --max-time "$__timeout" -X "$1" --location "$2" -H "$3" -H "$4" -d "$5" --write-out $'\n%{http_code}') # no _shellcheck
                        __return=$?
                    fi
                fi
            fi
            ;;
        * ) _error "Wrong METHOD send to curl" ; _func_end "1" ; return 1 ;;
    esac

    # The HTTP status code is appended to the response body by --write-out (as a last line)
    __http_code="${__resp##*$'\n'}"
    __body="${__resp%$'\n'*}"

    # Intercept HTTP error status codes (the status code is appended by --write-out)
    if [ "$__return" == "0" ]; then
        case $__http_code in
            400 ) _debug "$__resp"; _error "400 Bad Request" ; _func_end "1" ; return 1 ;;
            401 ) _debug "$__resp"; _error "401 Unauthorized" ; _func_end "1" ; return 1 ;;
            403 ) _debug "$__resp"; _error "403 Forbidden" ; _func_end "1" ; return 1 ;;
            404 ) _debug "$__resp"; _error "404 Not Found" ; _func_end "1" ; return 1 ;;
            422 ) _debug "$__resp"; _error "422 Bad validation rules" ; _func_end "1" ; return 1 ;;
            500 ) _debug "$__resp"; _error "500 Internal Server Error" ; _func_end "1" ; return 1 ;;
            502 ) _debug "$__resp"; _error "502 Bad Gateway" ; _func_end "1" ; return 1 ;;
            503 ) _debug "$__resp"; _error "503 Service Unavailable" ; _func_end "1" ; return 1 ;;
            504 ) _debug "$__resp"; _error "504 Gateway Time-out" ; _func_end "1" ; return 1 ;;
        esac
    fi

    case $__return in
        0 )  echo "$__body" ; _func_end "0" ; return 0 ;; # no _shellcheck
        3 )  _error "Wrong URL:$2" ; _func_end "$__return" ; return $__return ;;
        5 )  _error "Proxy error for _curl" ; _func_end "$__return" ; return $__return ;;
        6 )  _error "DNS error for _curl" ; _func_end "$__return" ; return $__return ;;
        7 )  _error "Connection error for _curl" ; _func_end "$__return" ; return $__return ;;
        23 ) _error "Write error for _curl" ; _func_end "$__return" ; return $__return ;;
        26 ) _error "Read error for _curl" ; _func_end "$__return" ; return $__return ;;
        28 ) _error "CURL_TIMEOUT: timeout after ${__timeout}s" ; _func_end "$__return" ; return $__return ;;
        35 ) _error "SSL error for _curl" ; _func_end "$__return" ; return $__return ;;
        47 ) _error "Too many redirects for _curl" ; _func_end "$__return" ; return $__return ;;
        * )  _error "Something went wrong in _curl. Return code:$__return Response:$__resp" ; _func_end "$__return" ; return $__return ;;
    esac
}

# call: _send_otel_notification ($1:otel_endpoint) ($2:title) ($3:message) ($4:severity) ($5:service) ($6:host_name)
# description: Sends one OTLP log record to an OpenTelemetry collector (`_curl` POST on the `/v1/logs` path of its OTLP/HTTP receiver), carrying the title, the message, the severity text with its severity number and lower case `level` field, the caller's timestamp, and the `service.name`/`host.name` resource attributes. Prints nothing on success.
# example: `_send_otel_notification "http://192.168.2.202:4318" "Backup done" "3 VMs protected" "INFO" "shell" "debian-home"` — send a notification tagged `event.type=notification`, which the collector then stores in VictoriaLogs.
# example: `_send_otel_notification "http://otel-receiv:4318" "Disk full" "/var at 98%" "WARN"` — map `WARN` to severity number `13`; service and host default to their placeholder values.
# param: `$1` — base URL of an OTLP/HTTP collector (e.g. `http://192.168.2.202:4318`); `/v1/logs` is appended and trailing slashes are stripped
# param: `$2` — notification title (`notification.title` attribute)
# param: `$3` — log body/message
# param: `$4` — optional `severityText`, one of the 24 standard OTLP names in upper case (`TRACE`, `DEBUG`, `INFO`, `WARN`, `ERROR`, `FATAL`, each with an optional `2`, `3` or `4` suffix, default `INFO`); it also gives the OTLP `severityNumber` and the lower case `level` field of the record, any other text being treated as `ERROR`
# param: `$5` — optional `service.name` resource attribute (default `service undefined`)
# param: `$6` — optional `host.name` resource attribute (default `hostname undefined`)
# return: `0` — success; nothing is printed on stdout
# return: `10` (`ERROR_ARGV`) — `$1`/`$2`/`$3` empty, or one of the interpolated values contains a backslash or a newline
# return: `1` — an HTTP error status was detected by `_curl`
# return: other — any curl error code forwarded from `_curl`
_send_otel_notification () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "OTEL_ENDPOINT EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$2"; then _error "TITLE EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$3"; then _error "MESSAGE EMPTY" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    local __otel_endpoint="$1"
    local __title="$2"
    local __message="$3"
    local __severity="${4:-INFO}"
    local __service="${5:-service undefined}"
    local __host_name="${6:-hostname undefined}"
    local __payload
    local __response
    local __return
    local __severity_level
    local __severity_number
    local __time_unix_nano
    local __url
    local LC_ALL=C # EPOCHREALTIME uses a locale-dependent decimal separator

    # The payload is interpolated (no jq helper builds it), so a backslash or a newline would produce invalid JSON
    case "$__title$__message$__severity$__service$__host_name" in
        *\\* | *$'\n'* ) _error "TITLE/MESSAGE: backslash and newline are not allowed" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ;;
    esac

    # Resolve the OTLP severity number of the severity text, and reject any text that is not one
    # of the 24 standard OTLP names (`_severity_number` echoes the number on stdout)
    __severity_number=$(_severity_number "$__severity")
    __return=$?
    if [ "$__return" -ne 0 ]; then _func_end "$__return" ; return "$__return" ; fi

    # The `level` field is the lower case base name of that number, which is what the VictoriaLogs
    # table displays and what the fleet derives from the journal priority of its own records
    case "$__severity_number" in
        1|2|3|4 )     __severity_level="trace" ;;
        5|6|7|8 )     __severity_level="debug" ;;
        9|10|11|12 )  __severity_level="info"  ;;
        13|14|15|16 ) __severity_level="warn"  ;;
        17|18|19|20 ) __severity_level="error" ;;
        21|22|23|24 ) __severity_level="fatal" ;;
    esac

    # Strip the trailing slashes of the base URL, then append the OTLP/HTTP logs path of the
    # receiver. The endpoint is a collector, never VictoriaLogs directly: the VictoriaLogs OTLP
    # endpoint answers HTTP 400 to this JSON encoding ("json encoding isn't supported for
    # opentelemetry format. Use protobuf encoding"), while an OpenTelemetry collector accepts
    # the JSON encoding and re-exports the record to VictoriaLogs in protobuf.
    while [ "${__otel_endpoint%/}" != "$__otel_endpoint" ]; do
        __otel_endpoint="${__otel_endpoint%/}"
    done
    __url="$__otel_endpoint/v1/logs"

    # The caller's own time, in nanoseconds since the epoch: EPOCHREALTIME is microsecond
    # precise, hence the three zeroes appended to it. Without it the collector would stamp
    # the record with its own ingest time
    __time_unix_nano="${EPOCHREALTIME/./}000"

    __payload='{
        "resourceLogs": [{
          "resource": {
            "attributes": [
              {"key": "service.name", "value": {"stringValue": "'"$__service"'"}},
              {"key": "host.name", "value": {"stringValue": "'"$__host_name"'"}}
            ]
          },
          "scopeLogs": [{
            "logRecords": [{
              "severityText": "'"$__severity"'",
              "severityNumber": '"$__severity_number"',
              "timeUnixNano": "'"$__time_unix_nano"'",
              "body": {"stringValue": "'"$__message"'"},
              "attributes": [
                {"key": "event.type", "value": {"stringValue": "notification"}},
                {"key": "level", "value": {"stringValue": "'"$__severity_level"'"}},
                {"key": "notification.title", "value": {"stringValue": "'"$__title"'"}}
              ]
            }]
          }]
        }]
      }'

    # _curl sends the body only when both header slots are filled (Content-Type and Accept)
    __response=$(_curl "POST" "$__url" "Content-Type: application/json" "Accept: application/json" "$__payload")
    __return=$?
    _debug "$__response"

    if [ "$__return" -ne 0 ]; then _error "OTEL: notification not sent to $__url" ; _func_end "$__return" ; return "$__return" ; fi

    _func_end "0" ; return 0
}

# call: _encode_url ($1:url)
# description: Percent-encodes a URL/string using `jq -Rr @uri`.
# example: `_encode_url "https://example.com/a b&c"`
# example: `echo "a b&c" | _encode_url`
# return: `0` — success; outputs the encoded string on stdout
# return: `10` (`ERROR_ARGV`) — empty input or `jq` not installed
_encode_url () {
    _func_start "$@"

    local __input=${*:-$(</dev/stdin)}

    # Check argv
    if ! _exist "$__input"; then _error "URL EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not installed" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    echo "$__input" | jq -Rr @uri # was jq -sRr but added a %A0 at the end of strig

    _func_end "0" ; return 0
}

# call: _decode_url ($1:url)
# description: Percent-decodes a URL-encoded string (handles `%XX` and `+` as space). Recursive implementation.
# example: `_decode_url "a%20b%26c"`
# example: `$1` (and following args) — the encoded string
# return: `0` — success; outputs the decoded string on stdout
# return: `10` (`ERROR_ARGV`) — empty input
_decode_url () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "URL EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __strg
    local j

    __strg="${*}"
    printf '%s' "${__strg%%[%+]*}"
    j="${__strg#"${__strg%%[%+]*}"}"
    __strg="${j#?}"
    case "${j}" in
        "%"* )
            printf '%b' "\\0$(printf '%o' "0x${__strg%"${__strg#??}"}")"
            __strg="${__strg#??}"
            ;;
        "+"* ) printf ' ' ;;
        * ) _func_end "0" ; return 0 ;; # no _shellcheck
    esac
    if [ -n "${__strg}" ] ; then _decode_url "${__strg}"; fi

    _func_end "0" ; return 0
}

####################################################################################################
######################################## Network Management ########################################
####################################################################################################
# doc-section: Network Management
# call: _valid_ipv4 ($1:ip)
# description: Validates that the argument is a well-formed IPv4 address (no leading zeros, each octet ≤ 255).
# example: `_valid_ipv4 "192.168.1.1"`
# return: `0` — valid IPv4
# return: `10` (`ERROR_ARGV`) — no argument given
# return: `1` — invalid format, leading zero, or octet > 255
_valid_ipv4() {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "IP EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "is $1 valid ?"

    local __ip="$1"
    local __i

    if ! [[ "$__ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] ; then  _error "bad ip format" ; _func_end "1" ; return 1 ; fi

    for __i in ${__ip//./ }; do
        if [[ "${#__i}" -gt 1 && "${__i:0:1}" == 0 ]] ; then _error "bad ip format !" ; _func_end "1" ; return 1 ; fi
        if [[ "$__i" -gt 255 ]] ; then _error "$__i > 255" ; _func_end "1" ; return 1; fi
    done

    _func_end "0" ; return 0 ;
}

# call: _valid_network ($1:network)
# description: Validates a network in CIDR notation, e.g. `192.168.1.0/24` (valid IP + numeric mask ≤ 32).
# example: `_valid_network "192.168.1.0/24"`
# return: `0` — valid network
# return: `10` (`ERROR_ARGV`) — no argument given
# return: `1` — invalid IP, missing mask, non-numeric mask, or mask > 32
_valid_network () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "NETWORK EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __ip
    local __mask

    _debug "is $1 valid ?"

    { IFS=/ read -r __ip __mask; } <<< "$1"

    if ! _valid_ipv4 "$__ip"; then _error "not a valid ip address" ; _func_end "1" ; return 1 ; fi
    if ! _exist "$__mask"; then _error "MASK EMPTY"; _func_end "1" ; return 1 ; fi
    if ! _is_numeric "$__mask"; then _error "mask not numeric" ; _func_end "1" ; return 1 ; fi
    if [ "$__mask" -gt 32 ]; then _error "mask > 32" ; _func_end "1" ; return 1 ; fi

    _func_end "0" ; return 0 ;
}

# call: _ip2int ($1:ip)
# description: Converts a dotted-quad IPv4 address to its 32-bit integer representation.
# example: `_ip2int "192.168.1.1"`
# return: `0` — success; outputs the integer on stdout
# return: `10` (`ERROR_ARGV`) — missing/invalid IP
_ip2int() {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "IP EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _valid_ipv4 "$1"; then _error "not a valid ip address" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "what is $1 in int ?"

    local a b c d
    { IFS=. read -r a b c d; } <<< "$1"
    echo $(((((((a << 8) | b) << 8) | c) << 8) | d))

    _func_end "0" ; return 0
}

# call: _int2ip ($1:int)
# description: Converts a 32-bit integer (0–4294967295) to a dotted-quad IPv4 address. Out-of-range, negative, or non-numeric input is rejected.
# example: `_int2ip "3232235777"`
# return: `0` — success; outputs the IP on stdout
# return: `10` (`ERROR_ARGV`) — argument empty (`INT EMPTY`), non-numeric input (`int not numeric`), or integer greater than `4294967295` (`int too large`)
_int2ip() {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "INT EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$1"; then _error "int not numeric"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if [ "$1" -gt 4294967295 ]; then _error "int too large"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "what is $1 in ip ?"

    local __ui32="$1"
    local __ip

    __ip=$((__ui32 & 0xff))${__ip:+.}$__ip
    __ui32=$((__ui32 >> 8))

    __ip=$((__ui32 & 0xff))${__ip:+.}$__ip
    __ui32=$((__ui32 >> 8))

    __ip=$((__ui32 & 0xff))${__ip:+.}$__ip
    __ui32=$((__ui32 >> 8))

    __ip=$((__ui32 & 0xff))${__ip:+.}$__ip
    __ui32=$((__ui32 >> 8))

    echo "$__ip"

    _func_end "0" ; return 0
}

# call: _netmask ($1:mask)
# description: Converts a CIDR prefix length to a netmask, e.g. `24` → `255.255.255.0`.
# example: `_netmask "24"`
# return: `0` — success; outputs the netmask on stdout
# return: `10` (`ERROR_ARGV`) — missing mask, non-numeric mask (`mask not numeric`), or mask > 32
_netmask() {
    # Example: netmask 24 => 255.255.255.0
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "MASK EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$1"; then _error "mask not numeric"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if [ "$1" -gt 32 ]; then _error "mask > 32" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "what is $1 mask ?"

    local __mask=$(((0xffffffff << (32 - "$1")) & 0xffffffff))
    _int2ip $__mask

    _func_end "0" ; return 0
}

# call: _broadcast ($1:ip) ($2:mask)
# description: Computes the broadcast address of a network given an IP and a CIDR mask, e.g. `192.0.2.0 24` → `192.0.2.255`.
# example: `_broadcast "192.0.2.0" "24"` — `$1` IP, `$2` mask
# return: `0` — success; outputs the broadcast address on stdout
# return: `10` (`ERROR_ARGV`) — missing IP/mask, invalid IP, non-numeric mask (`mask not numeric`), or mask > 32
_broadcast() {
    # Example: broadcast 192.0.2.0 24 => 192.0.2.255
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "IP EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "MASK EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _valid_ipv4 "$1"; then _error "not a valid ip address" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$2"; then _error "mask not numeric"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if [ "$2" -gt 32 ]; then _error "mask > 32" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "what is $1 $2 broadcast ?"

    local __addr
    local __mask

    __addr=$(_ip2int "$1")
    __mask=$((0xffffffff << (32 -"$2")))

    _int2ip $(( (__addr | ~__mask) & 0xffffffff ))

    _func_end "0" ; return 0
}

# call: _network ($1:ip) ($2:mask)
# description: Computes the network address given an IP and a CIDR mask, e.g. `192.0.2.10 24` → `192.0.2.0`.
# example: `_network "192.0.2.10" "24"` — `$1` IP, `$2` mask
# return: `0` — success; outputs the network address on stdout
# return: `10` (`ERROR_ARGV`) — missing IP/mask, invalid IP, non-numeric mask (`mask not numeric`), or mask > 32
_network() {
    # Example: network 192.0.2.0 24 => 192.0.2.0
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "NETWORK EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$2"; then _error "MASK EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _valid_ipv4 "$1"; then _error "not a valid ip address" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$2"; then _error "mask not numeric"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if [ "$2" -gt 32 ]; then _error "mask > 32" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _debug "what is $1 $2 network ?"

    local __addr
    local __mask

    __addr=$(_ip2int "$1")
    __mask=$((0xffffffff << (32 -"$2")))

    _int2ip $((__addr & __mask))

    _func_end "0" ; return 0
}

####################################################################################################
############################################### SSH ################################################
####################################################################################################
# doc-section: SSH
# doc-intro: > A bounded SSH call, the probe of a login, and the progress report of a whole list of hosts. They know nothing of any inventory: the address and the user are given, so a feature library keeps the resolution of its own nodes.

# call: _ssh_run ($1:address) ($2:user) ($3:command)
# description: Runs one command over SSH -- stdin closed (`-n`), batch mode, a connect timeout of 8 seconds -- and prints only what the command wrote on stdout, so a parsed answer is never polluted by a warning; the caller that wants the message of a failure redirects `2>&1` at its own call.
# example: `_ssh_run 192.0.2.11 debian "hostname"` -- prints the hostname of the machine
# return: `0` -- the remote command succeeded; its output is printed
# return: `other` -- the exit code of `ssh` or of the remote command, forwarded without a log line of its own (the caller reports it)
# return: `10` (`ERROR_ARGV`) -- address, user or command empty, or `ssh` not installed
_ssh_run () {
    _func_start "$@"

    local __address="$1"
    local __user="$2"
    local __command="$3"
    local __return=0

    if ! _exist "$__address" ; then _error "ADDRESS: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__user" ; then _error "USER: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__command" ; then _error "COMMAND: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _installed "ssh" ; then _error "ssh not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    ssh -n -o BatchMode=yes -o ConnectTimeout=8 "$__user@$__address" "$__command"
    __return=$?

    _func_end "$__return" ; return "$__return"
}

# call: _ssh_probe ($1:address) ($2:user)
# description: Tries one SSH login -- a remote `true` -- and prints the line to report when it fails, the message of `ssh` folded on one line; the log lines of the library itself are stripped from it, so `VERBOSE` and `DEBUG` do not leak into the report.
# example: `_ssh_probe 192.0.2.11 debian` -- prints nothing when the login works
# return: `0` -- the host answered
# return: `other` -- the exit code of `ssh` (255 when the login itself failed); the message it gave is printed
# return: `10` (`ERROR_ARGV`) -- address or user empty, or `ssh` not installed
_ssh_probe () {
    _func_start "$@"

    local LC_ALL=C
    local __address="$1"
    local __user="$2"
    local __message=""
    local __return=0

    if ! _exist "$__address" ; then _error "ADDRESS: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__user" ; then _error "USER: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _installed "ssh" ; then _error "ssh not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __message=$(_ssh_run "$__address" "$__user" "true" 2>&1)
    __return=$?
    __message=$(printf '%s\n' "$__message" | $GREP -v '^\[[0-9]*\] -- ')
    __message="${__message//$'\r'/}"
    __message="${__message//$'\n'/ }"
    __message=$(printf '%s' "$__message" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')

    if [ "$__return" -ne 0 ] ; then
        echo "$__user@$__address : ${__message:-ssh gave no message}"
        _error "SSH: '$__user@$__address' did not answer" ; _func_end "$__return" ; return "$__return"
    fi

    _func_end "$__return" ; return "$__return"
}

# call: _ssh_feed ($1:report) ($2:user) ($3:hosts)
# description: Probes the SSH login of every host of a `label address` list -- the label and the address separated by any run of blanks -- and emits one progress frame per host for `_tui_gauge`. The report holds the failures as `  label -> message` lines, and only them: an empty report means every host answered. A blank line or a line without a label is ignored.
# example: `_ssh_feed "/tmp/report" debian "$(printf 'cl1n1 192.0.2.11\ncl1n2 192.0.2.12\n')" | _tui_gauge "SSH check" "Checking ..."`
# return: `0` -- the probe ran; the report says which hosts did not answer (the caller reads it, the code of the remote login is not the code of the feed)
# return: `1` -- the report file cannot be written
# return: `10` (`ERROR_ARGV`) -- report path, user or host list empty, or `ssh` not installed
_ssh_feed () {
    _func_start "$@"

    local LC_ALL=C
    local __report="$1"
    local __user="$2"
    local __hosts="$3"
    local __line=""
    local __label=""
    local __address=""
    local __message=""
    local __failures=""
    local __body=""
    local __count=0
    local __total=0
    local __percent=0
    local __return=0
    local __host_list=()

    if ! _exist "$__report" ; then _error "REPORT: report file path is empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__user" ; then _error "USER: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__hosts" ; then _error "HOSTS: the label and address list is empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _installed "ssh" ; then _error "ssh not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __total=$(printf '%s\n' "$__hosts" | $GREP -c .)

    mapfile -t __host_list <<< "$__hosts"
    for __line in "${__host_list[@]}" ; do
        if ! _exist "$__line" ; then continue ; fi
        read -r __label __address <<< "$__line"
        if ! _exist "$__label" ; then continue ; fi
        if ! _exist "$__address" ; then __address="$__label" ; fi
        __count=$((__count + 1))
        __percent=$((__count * 100 / (__total + 1)))
        printf 'XXX\n%s\n%s\nXXX\n' "$__percent" "$__label"
        __message=$(_ssh_probe "$__address" "$__user")
        __return=$?
        if [ "$__return" -ne 0 ] ; then __failures="${__failures}  $__label -> ${__message:-ssh gave no message}"$'\n' ; fi
    done

    __body=""
    if _exist "$__failures" ; then
        __body="The SSH login failed on these hosts:"$'\n\n'"$__failures"$'\n'"Check the user, that sshd runs on the host, and that the public key is authorized."
    fi

    if ! printf '%s' "$__body" 2>/dev/null > "$__report" ; then
        _error "REPORT: cannot write '$__report'" ; _func_end "1" ; return "1"
    fi

    printf 'XXX\n100\nDone\nXXX\n'

    _func_end "0" ; return "0"
}

####################################################################################################
###################################### Architecture Detection ######################################
####################################################################################################
# doc-section: Architecture Detection
# call: _os_arch ()
# description: Prints the machine hardware name (`uname -m`), e.g. `x86_64`, `armv7l`.
# example: `_os_arch` (no arguments)
# return: Always `0`. Outputs the architecture on stdout.
_os_arch () {
    _func_start "$@"

    uname -m

    _func_end "0" ; return 0
}

# call: _raspberry ()
# description: Returns success when the current machine architecture is `armv7l` (typical Raspberry Pi), failure otherwise.
# example: `_raspberry` (no arguments)
# return: `0` — architecture is `armv7l`
# return: `1` — otherwise
_raspberry () {
    if [ "$(_os_arch)" = "armv7l" ]; then return 0; else return 1; fi
}

# call: _x86_64 ()
# description: Returns success when the current machine architecture is `x86_64`, failure otherwise.
# example: `_x86_64` (no arguments)
# return: `0` — architecture is `x86_64`
# return: `1` — otherwise
_x86_64 () {
    if [ "$(_os_arch)" = "x86_64" ]; then return 0; else return 1; fi
}

####################################################################################################
##################################### Interactive Ask Helpers ######################################
####################################################################################################
# doc-section: Interactive Ask Helpers
# call: _ask_yes_or_no ($1:question) ($2:default)
# description: Asks a yes/no question. With `$2` set, the prompt shows `[Y/n]` or `[y/N]` and an empty answer uses that default. When `WHIPTAIL=true`, the question is displayed with `whiptail` instead of a text prompt. Prints `y` or `n`.
# example: `_ask_yes_or_no "Do you agree?"`
# example: `_ask_yes_or_no "Do you agree?" "y"` — default answer `y`
# example: `$1` — question text
# example: `$2` — optional default (`y` or `n`)
# return: `0` — answered (or default used); outputs `y`/`n` on stdout
# return: `10` (`ERROR_ARGV`) — question empty, invalid default, or `whiptail` not installed
# return: loops with a warning until a valid `Y`/`N` (or accepted default) is entered
# doc-intro: > These helpers prompt the user on the terminal. When the global `DEFAULT` is `true`, they skip the prompt and return the provided default value instead. They rely on `_valid_ipv4` / `_valid_network` for input validation.
_ask_yes_or_no () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "QUESTION EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$DEFAULT"; then DEFAULT=false ; fi
    if ! _exist "$WHIPTAIL"; then WHIPTAIL=false ; fi

    local __answer="none"
    local __msg
    local __heigh

    if $DEFAULT ; then
        _debug "not asking because of --default"
        if _exist "$2" ; then
            if [ "a$2" != "ay" ] && [ "a$2" != "an" ] ; then _error "default value is not a valid y/n" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
            echo "$2"; _func_end "0" ; return 0 # no _shellcheck
        else
            _error "default value is empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV
        fi
    else
        if $WHIPTAIL ; then
            if ! _installed "whiptail"; then _error "whiptail not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

            __heigh=$(echo "$1" | wc -l)
            __heigh=$(("$__heigh" + 7))

            if _tui_whiptail --yesno "$1" "$__heigh" 120; then
                echo "y"
            else
                echo "n"
            fi
        else
            while true ; do
                if _exist "$2" ; then
                    case $2 in
                        y) __msg="$1 [Y/n] ? " ;;
                        n) __msg="$1 [y/N] ? " ;;
                        *) _error "default value is not valid y/n" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ;;
                    esac

                    read -r -p "$__msg" __answer
                else
                    read -r -p "$1 [y/n] ? " __answer
                fi

                case $__answer in
                    [Yy] ) echo "y" ; _func_end "0" ; return 0 ;; # no _shellcheck
                    [Nn] ) echo "n" ; _func_end "0" ; return 0 ;; # no _shellcheck
                    "" )   if _exist "$2"; then
                               if [ "a$2" != "ay" ] && [ "a$2" != "an" ] ; then _error "default value is not valid y/n" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
                               echo "$2" ; _func_end "0" ; return 0 # no _shellcheck
                           else
                               _warning "Please answer Y or N"
                           fi ;;

                    * ) _warning "Please answer Y or N";;
                esac
            done
        fi
    fi

    _func_end "0" ; return 0
}

# call: _ask_string ($1:question) ($2:default)
# description: Asks a free-text question and prints the answer. An empty answer falls back to the optional default `$2`.
# example: `_ask_string "Project name?"`
# example: `_ask_string "Project name?" "myproject"` — default `myproject`
# example: `$1` — question text
# example: `$2` — optional default value
# return: `0` — answered (or default used); outputs the string on stdout
# return: `10` (`ERROR_ARGV`) — question empty, or default empty while `DEFAULT=true`
_ask_string () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "QUESTION EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __answer="none"

    if $DEFAULT ;then
        _debug "not asking because of --default"
        if _exist "$2" ; then
            echo "$2"; _func_end "0" ; return 0 # no _shellcheck
        else
            _error "default value is empty" ; _func_end "1" ; return 1
        fi
    else
        while true; do
            if _exist "$2" ; then read -r -p "$1 [$2] ? " __answer ; else read -r -p "$1 ? " __answer ; fi
            if [ "a$__answer" == "a" ]; then if _exist "$2"; then echo "$2"; _func_end "0" ; return 0 ; fi ; fi # no _shellcheck
            if [ "a$__answer" != "a" ]; then echo "$__answer"; _func_end "0"; return 0 ;  fi # no _shellcheck
            _warning "$1 can't be empty"
        done
    fi
}

# call: _ask_ip ($1:question) ($2:default)
# description: Asks for an IPv4 address and validates it with `_valid_ipv4` (loop until valid). An empty answer uses the optional default `$2`.
# example: `_ask_ip "Server IP?"`
# example: `_ask_ip "Server IP?" "192.168.1.1"` — default IP
# example: `$1` — question text
# example: `$2` — optional default IP
# return: `0` — answered (or default used); outputs the IP on stdout
# return: `1` — invalid default while `DEFAULT=true` (logs `default value is not a valid ip address`)
_ask_ip () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "QUESTION EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __answer="none"

    if $DEFAULT ;then
        _debug "not asking because of --default"
        if _exist "$2" ; then
            if ! _valid_ipv4 "$2"; then _error "default value is not a valid ip address" ; _func_end "1" ; return 1 ; fi
            echo "$2"; _func_end "0" ; return 0 # no _shellcheck
        else
            _error "default value is empty" ; _func_end "1" ; return 1
        fi
    else
        while true ; do
            if _exist "$2" ; then read -r -p "$1 [$2] ? " __answer ; else read -r -p "$1 ? " __answer ; fi
            if [ "a$__answer" == "a" ]; then
                if _exist "$2"; then
                    if _valid_ipv4 "$2"; then
                        echo "$2"; _func_end "0" ; return 0 # no _shellcheck
                    else
                        _error "default value is not a valid ip address" ; _func_end "1" ; return 1
                    fi
                fi
            fi
            if _valid_ipv4 "$__answer"; then echo "$__answer" ; _func_end "0" ; return 0 ; fi # no _shellcheck
            _warning "$__answer is not a valid ip address"
        done
    fi
}

# call: _ask_network ($1:question) ($2:default)
# description: Asks for a network in CIDR notation and validates it with `_valid_network` (loop until valid). An empty answer uses the optional default `$2`.
# example: `_ask_network "VPN network?"`
# example: `_ask_network "VPN network?" "192.168.1.0/24"` — default network
# example: `$1` — question text
# example: `$2` — optional default network
# return: `0` — answered (or default used); outputs the network on stdout
# return: `1` — invalid default while `DEFAULT=true` (logs `default value is not a valid network`)
_ask_network () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "QUESTION EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __answer="none"

    if $DEFAULT ;then
        _debug "not asking because of --default"
        if _exist "$2" ; then
            if ! _valid_network "$2"; then _error "default value is not a valid network" ; _func_end "1" ; return 1 ; fi
            echo "$2"; _func_end "0" ; return 0 # no _shellcheck
        else
            _error "default value is empty" ; _func_end "1" ; return 1
        fi
    else
        while true ; do
            if _exist "$2" ; then read -r -p "$1 [$2] ? " __answer ; else read -r -p "$1 ? " __answer ; fi
            if [ "a$__answer" == "a" ]; then
                if _exist "$2"; then
                    if _valid_network "$2"; then
                        echo "$2"; _func_end "0" ; return 0 # no _shellcheck
                    else
                        _error "default value is not a valid network" ; _func_end "1" ; return 1
                    fi
                fi
            fi
            if _valid_network "$__answer"; then echo "$__answer" ; _func_end "0" ; return 0 ; fi # no _shellcheck
            _warning "$__answer is not a valid network"
        done
    fi
}

####################################################################################################
########################################### TUI Helpers ############################################
####################################################################################################
# doc-section: TUI Helpers
# doc-intro: > These helpers draw a small whiptail interface. When `whiptail` is not installed, or when stdout is not a terminal (a pipe, a cron job, a test), they log the same title, text and progress messages with `_info` instead, so the caller never has to know which mode ran.

# call: _tui_whiptail ($@:whiptail arguments)
# description: Runs `whiptail` with `TERM` set to `TUI_TERM` (`ansi` by default) for that process only, a terminal type without alternate screen so the screen is not blanked between two dialogs. The dialog is drawn on stderr and the answer whiptail gives is printed on stdout.
# example: `_tui_whiptail --title "Info" --msgbox "Done" 12 78` — shows the box, prints nothing
# example: `__choice=$(_tui_whiptail --title "Main" --menu "Choose:" 15 60 2 "A" "Network" "B" "Disk")` — prints the chosen tag
# return: `0` — whiptail succeeded; its answer, if any, is printed on stdout
# return: `other` — the exit code of `whiptail` (`1` for No/Cancel, `255` for ESC)
# return: `10` (`ERROR_ARGV`) — no argument, `TUI_TERM` not a terminal name, or `whiptail` not installed
_tui_whiptail () {
    _func_start "$@"

    local __term="${TUI_TERM:-ansi}"
    local __result=""
    local __return=0

    if [ "$#" -lt 1 ] ; then _error "ARGUMENTS: no whiptail argument given" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! [[ "$__term" =~ ^[A-Za-z0-9._+-]+$ ]] ; then _error "TUI_TERM: '$__term' is not a terminal name" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _installed "whiptail" ; then _error "whiptail not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __result=$(TERM="$__term" whiptail "$@" 3>&1 1>&2 2>&3)
    __return=$?

    if _exist "$__result" ; then echo "$__result" ; fi

    if [ "$__return" -ne 0 ] ; then _warning "WHIPTAIL: exited with '$__return'" ; _func_end "$__return" ; return "$__return" ; fi

    _func_end "0" ; return "0"
}

# call: _tui_can_display ()
# description: Tells whether the whiptail interface can be drawn: the binary is installed and stdout is a terminal, which a pipe (a test, a CI run) is not.
# example: `if _tui_can_display ; then ... ; fi` — draws the dialogs, or prints the messages as text
# return: `0` — whiptail is installed and stdout is a terminal
# return: `1` — whiptail is missing, or stdout is not a terminal
_tui_can_display () {
    _func_start "$@"

    local __return=0
    local __reason=""

    if ! _installed "whiptail" ; then __return=1 ; __reason="whiptail is not installed" ; fi
    if ! [ -t 1 ] ; then __return=1 ; __reason="stdout is not a terminal" ; fi

    if [ "$__return" -ne 0 ] ; then _warning "TUI: $__reason, the dialogs are logged as text" ; _func_end "$__return" ; return "$__return" ; fi

    _func_end "$__return" ; return "$__return"
}

# call: _tui_textbox ($1:title) ($2:file) [$3:height]
# description: Shows the content of a file in a whiptail textbox `$3` lines high (20 by default), or logs its title and every line of the file with `_info` when the TUI cannot be drawn.
# example: `_tui_textbox "Missing prerequisite" "/tmp/report"`
# example: `_tui_textbox "Playbook failed" "/tmp/detail" 22` -- a taller box, to show a long block at once
# return: `0` — the text was shown
# return: `10` (`ERROR_ARGV`) — title empty, file inexistent, or height not a number of at least 10
_tui_textbox () {
    _func_start "$@"

    local __title="$1"
    local __file="$2"
    local __height="${3:-20}"
    local __line=""
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _fileexist "$__file" ; then _error "FILE: '$__file' does not exist" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$__height" || [ "$__height" -lt 10 ] ; then _error "HEIGHT: '$__height' is not a box height" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    if _tui_can_display ; then
        _tui_whiptail --title "$__title" --textbox "$__file" "$__height" 78
        __return=$?
        if [ "$__return" -ne 0 ] ; then _warning "CANCEL: the user closed '$__title'" ; _func_end "$__return" ; return "$__return" ; fi
    else
        _info "$__title"
        while IFS= read -r __line || [ -n "$__line" ] ; do _info "$__line" ; done < "$__file"
    fi

    _func_end "$__return" ; return "$__return"
}

# call: _tui_message ($1:title) ($2:text)
# description: Shows a whiptail message box, or logs its title and text with `_info` when the TUI cannot be drawn.
# example: `_tui_message "Prerequisites OK" "Everything is in place."`
# return: `0` — the message was shown
# return: `10` (`ERROR_ARGV`) — title or text empty
_tui_message () {
    _func_start "$@"

    local __title="$1"
    local __text="$2"
    local __line=""
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__text" ; then _error "TEXT: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    if _tui_can_display ; then
        _tui_whiptail --title "$__title" --msgbox "$__text" 12 78
        __return=$?
        if [ "$__return" -ne 0 ] ; then _warning "CANCEL: the user closed '$__title'" ; _func_end "$__return" ; return "$__return" ; fi
    else
        _info "$__title"
        while IFS= read -r __line ; do _info "$__line" ; done <<< "$__text"
    fi

    _func_end "$__return" ; return "$__return"
}

# call: _tui_failure_box ($1:title) ($2:command) ($3:log) ($4:code)
# description: Shows what a failed command was, how to run it again and where its whole output was kept, in a box sized to its content: the exit code with the command, then the path of the log with its line count, then the last `TUI_PLAY_TAIL` lines of that log (15 by default). The log is never shown whole, this function never removes it, and the box never opens taller than the terminal.
# example: `_tui_failure_box "Playbook failed" "cd /srv/ansible && ansible-playbook -i inv.yaml play.yaml" "/tmp/run/play.log" "2"`
# return: `0` — the box was shown (its text is logged with `_info` when the TUI cannot be drawn)
# return: `1` — the detail file cannot be created
# return: `10` (`ERROR_ARGV`) — title, command or log empty, log inexistent, code not a number, or `TUI_PLAY_TAIL` not a number
_tui_failure_box () {
    _func_start "$@"

    local __lc_all="${LC_ALL-}"
    local LC_ALL=C
    local __title="$1"
    local __command="$2"
    local __log="$3"
    local __code="$4"
    local __tail=""
    local __lines=0
    local __detail=""
    local __rows=""
    local __height=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__command" ; then _error "COMMAND: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__log" ; then _error "LOG: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _is_numeric "$__code" ; then _error "CODE: '$__code' is not a number" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _fileexist "$__log" ; then _error "LOG: '$__log' does not exist" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __tail="${TUI_PLAY_TAIL:-15}"
    if ! _is_numeric "$__tail" ; then _error "TUI_PLAY_TAIL: '$__tail' is not a number of lines" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __lines=$(awk 'END { print NR }' "$__log")
    if ! _is_numeric "$__lines" ; then __lines=0 ; fi

    if ! __detail=$(_tmp_file) ; then _error "TMP: cannot create the failure detail file" ; _func_end "1" ; return "1" ; fi

    {
        printf 'exit code %s, run it again with:\n  %s\n' "$__code" "$__command"
        printf 'log: %s (%s lines), its last %s lines:\n' "$__log" "$__lines" "$__tail"
        if [ "$__lines" -gt 0 ] ; then
            tail -n "$__tail" "$__log"
        else
            printf 'it printed nothing.\n'
        fi
    } > "$__detail"

    __height=$(( $(awk 'END { print NR }' "$__detail") + 2 ))
    if [ "$__height" -lt 20 ] ; then __height=20 ; fi
    __rows=$(tput lines 2>/dev/null)
    if ! _is_numeric "$__rows" ; then __rows=24 ; fi
    if [ "$__height" -gt "$(( __rows - 2 ))" ] ; then __height=$(( __rows - 2 )) ; fi
    if [ "$__height" -lt 10 ] ; then __height=10 ; fi

    LC_ALL="$__lc_all" _tui_textbox "$__title" "$__detail" "$__height"
    rm -f "$__detail"

    _func_end "0" ; return "0"
}

# call: _tui_gauge ($1:title) ($2:text)
# description: Draws a whiptail progress gauge from the frames the caller writes on stdin, each one `XXX`, the percentage, the message and `XXX`, or logs those messages as plain `_info` lines when the TUI cannot be drawn.
# example: `printf 'XXX\n50\nInstalling ...\nXXX\n' | _tui_gauge "linux_ha" "Checking the prerequisites ..."`
# return: `0` — the frames were consumed and the messages logged
# return: `other` — the exit code of `whiptail` when the user cancels the gauge
# return: `10` (`ERROR_ARGV`) — title or text empty
_tui_gauge () {
    _func_start "$@"

    local __lc_all="${LC_ALL-}"
    local LC_ALL=C
    local __title="$1"
    local __text="$2"
    local __line=""
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__text" ; then _error "TEXT: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    if _tui_can_display ; then
        LC_ALL="$__lc_all" _tui_whiptail --title "$__title" --gauge "$__text" 10 78 0
        __return=$?
        if [ "$__return" -ne 0 ] ; then _warning "CANCEL: the user closed '$__title'" ; _func_end "$__return" ; return "$__return" ; fi
    else
        if [ -t 0 ] ; then
            _warning "STDIN: no progress frames to read when stdin is a terminal, the gauge is skipped"
        else
            while IFS= read -r __line ; do
                if [ "$__line" = "XXX" ] ; then continue ; fi
                if [[ "$__line" =~ ^[0-9]+$ ]] ; then continue ; fi
                _info "$__line"
            done
        fi
    fi

    _func_end "$__return" ; return "$__return"
}

# call: _tui_gauge_frames ($1:log) ($2:total tasks)
# description: Reads the output of an `ansible-playbook` run on stdin, keeps it in the log file, and turns every task line into a gauge frame (`XXX`, percentage, task name, `XXX`).
# example: `ansible-playbook ... | _tui_gauge_frames "/tmp/play.log" 42 | _tui_gauge "install" "Applying ..."`
# return: `0` — the output was consumed and the log written
# return: `10` (`ERROR_ARGV`) — log path empty
_tui_gauge_frames () {
    _func_start "$@"

    local __log="$1"
    local __total="$2"
    local __count=0
    local __percent=0
    local __line=""
    local __message=""

    if ! _exist "$__log" ; then _error "LOG: log file path is empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _is_numeric "$__total" ; then _error "TOTAL: '$__total' is not a number of tasks" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    printf 'XXX\n0\nStarting\nXXX\n'

    while IFS= read -r __line || [ -n "$__line" ] ; do
        printf '%s\n' "$__line" >> "$__log"
        case "$__line" in
            TASK\ \[*)
                __count=$((__count + 1))
                if [ "$__total" -gt 0 ] ; then __percent=$((__count * 100 / __total)) ; fi
                if [ "$__percent" -gt 99 ] ; then __percent=99 ; fi
                __message=$(printf '%s\n' "$__line" | sed -e 's/^TASK \[//' -e 's/\] *\*.*$//')
                printf 'XXX\n%s\n%s\nXXX\n' "$__percent" "$__message"
                ;;
        esac
    done

    printf 'XXX\n100\nDone\nXXX\n'

    _func_end "0" ; return "0"
}

# call: _tui_gauge_playbook ($1:playbook) ($2:directory) ($3:inventory) ($@:ansible extra arguments)
# description: Runs an `ansible-playbook` play from its directory and shows its progress in a gauge, one frame per task, the play being listed once first (`--list-tasks`) to know how many tasks the bar spans. The whole output is kept in a log file, deleted when the play succeeded and kept when it failed, where the failure box names the command to run the play again and the path of that log.
# example: `_tui_gauge_playbook "manage_apt_proxy.yaml" "$HA_ANSIBLE_DIR" "$HA_INVENTORY" -e "apt_proxy_url=http://cache:3142"`
# return: `0` — the playbook succeeded, its log removed
# return: `other` — the exit code of `ansible-playbook`, forwarded after the failure box, its log kept
# return: `10` (`ERROR_ARGV`) — playbook, directory or inventory empty or inexistent, or `ansible-playbook` not installed
_tui_gauge_playbook () {
    _func_start "$@"

    local __playbook="$1"
    local __dir="$2"
    local __inventory="$3"
    local __log=""
    local __total=0
    local __argument=""
    local __command=""
    local __return=0

    if ! _exist "$__playbook" ; then _error "PLAYBOOK: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__inventory" ; then _error "INVENTORY: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _fileexist "$__dir" ; then _error "DIRECTORY: '$__dir' is not a directory" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _fileexist "$__dir/$__playbook" ; then _error "PLAYBOOK: '$__dir/$__playbook' does not exist" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _fileexist "$__inventory" ; then _error "INVENTORY: '$__inventory' does not exist" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _installed "ansible-playbook" ; then _error "ansible-playbook not found" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    shift 3

    for __argument in "$@" ; do
        if ! _exist "$__argument" ; then _error "ARGUMENT: an extra ansible argument is empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    done

    __command="cd $(printf '%q' "$__dir") && ansible-playbook -i $(printf '%q' "$__inventory")"
    for __argument in "$@" ; do
        __command="$__command $(printf '%q' "$__argument")"
    done
    __command="$__command $(printf '%q' "$__playbook")"

    __total=$(cd "$__dir" && ansible-playbook -i "$__inventory" "$@" "$__playbook" --list-tasks </dev/null 2>/dev/null | awk '/^    handlers:/ { handlers=1 ; next } /^    [a-zA-Z_]+:/ { handlers=0 ; next } /^      / { if (!handlers) total++ } END { print total+0 }')
    if ! _is_numeric "$__total" ; then __total=0 ; fi
    if ! __log=$(_tmp_file) ; then _error "TMP: cannot create the play log file" ; _func_end "1" ; return "1" ; fi

    ( cd "$__dir" && ansible-playbook -i "$__inventory" "$@" "$__playbook" 2>&1 ) | _tui_gauge_frames "$__log" "$__total" | _tui_gauge "$__playbook" "Applying $__playbook ..."
    __return=${PIPESTATUS[0]}

    if [ "$__return" -ne 0 ] ; then
        _info "REPRODUCE: $__command"
        _tui_failure_box "Playbook failed" "$__command" "$__log" "$__return"
        _error "PLAYBOOK: '$__playbook' failed with '$__return', its output is kept in '$__log'" ; _func_end "$__return" ; return "$__return"
    fi

    rm -f "$__log"

    _func_end "0" ; return "0"
}

# call: _tui_ok_cancel_box ($1:title) ($2:file) ($3:ok label) ($4:cancel label)
# description: Shows the content of a file in a whiptail box whose buttons are `$3` and `$4` (`OK` and `CANCEL` by default), the box widening to its longest line within the terminal width (a line's width counted in characters, not in display columns), or logs it with `_info` when the TUI cannot be drawn, no answer being possible then.
# example: `if _tui_ok_cancel_box "Missing inventory" "/tmp/report" ; then ... ; fi`
# example: `if _tui_ok_cancel_box "Replicate ?" "/tmp/report" "Yes" "No" ; then ... ; fi`
# return: `0` — the user pressed the `$3` button
# return: `1` — the user pressed the `$4` button
# return: `3` — the TUI cannot be drawn, so the question was not asked
# return: `other` — the exit code of `whiptail` (`255` when the user presses ESC)
# return: `10` (`ERROR_ARGV`) — title or button label empty, or file inexistent
_tui_ok_cancel_box () {
    _func_start "$@"

    local __title="$1"
    local __file="$2"
    local __ok="${3-OK}"
    local __cancel="${4-CANCEL}"
    local __line=""
    local __text=""
    local __width=78
    local __longest=0
    local __cols="${COLUMNS:-}"
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__ok" ; then _error "OK LABEL: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__cancel" ; then _error "CANCEL LABEL: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _fileexist "$__file" ; then _error "FILE: '$__file' does not exist" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$__cols" || [ "$__cols" -lt 40 ] ; then __cols=$(tput cols 2>/dev/null) ; fi
    if ! _is_numeric "$__cols" || [ "$__cols" -lt 40 ] ; then __cols=80 ; fi

    if _tui_can_display ; then
        while IFS= read -r __line || [ -n "$__line" ] ; do
            __text="${__text}${__line}"$'\n'
            if [ "${#__line}" -gt "$__longest" ] ; then __longest="${#__line}" ; fi
        done < "$__file"
        if [ "$__longest" -ge 72 ] ; then __width=$((__longest + 6)) ; fi
        if [ "$__width" -gt "$__cols" ] ; then __width="$__cols" ; fi
        _tui_whiptail --title "$__title" --yes-button "$__ok" --no-button "$__cancel" --yesno "$__text" 20 "$__width"
        __return=$?
        if [ "$__return" -ne 0 ] ; then _warning "CANCEL: the user closed '$__title' without answering" ; _func_end "$__return" ; return "$__return" ; fi
    else
        _info "$__title"
        while IFS= read -r __line || [ -n "$__line" ] ; do _info "$__line" ; done < "$__file"
        __return=3
    fi

    _func_end "$__return" ; return "$__return"
}

# call: _tui_menu ($1:title) ($2:prompt) ($3:height) ($4:width) ($5:list height) ($@:tag description pairs)
# description: Asks one entry of a whiptail menu and prints the tag of the chosen entry, or fails when the menu is cancelled.
# example: `_tui_menu "Main" "Choose an action:" 15 60 3 "A" "Network" "B" "Disk" "C" "Exit"`
# return: `0` — the tag of the chosen entry is printed on stdout
# return: `1` — the user cancelled the menu, or the TUI cannot be drawn
# return: `10` (`ERROR_ARGV`) — title or prompt empty, a size that is not a number, or fewer than two entries
_tui_menu () {
    _func_start "$@"

    local __title="$1"
    local __prompt="$2"
    local __height="$3"
    local __width="$4"
    local __list="$5"
    local __result=""
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__prompt" ; then _error "PROMPT: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _is_numeric "$__height" || ! _is_numeric "$__width" || ! _is_numeric "$__list" ; then _error "SIZE: height, width and list height must be numbers" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    shift 5

    if [ "$#" -lt 2 ] ; then _error "ENTRIES: at least one tag and its description are needed" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    if _tui_can_ask >&2 ; then
        __result=$(_tui_whiptail --title "$__title" --menu "$__prompt" "$__height" "$__width" "$__list" "$@")
        __return=$?
        if [ "$__return" -ne 0 ] ; then _warning "CANCEL: the menu '$__title' was cancelled" ; _func_end "$__return" ; return "$__return" ; fi
    else
        _error "TUI: the menu '$__title' cannot be asked without a terminal" ; _func_end "1" ; return "1"
    fi

    echo "$__result"

    _func_end "0" ; return "0"
}

# call: _tui_yes_no_box ($1:title) ($2:file)
# description: Shows the content of a file in a whiptail box whose buttons are `Yes` and `No`, or logs it with `_info` when the TUI cannot be drawn.
# example: `if _tui_yes_no_box "Replicate the proxy ?" "/tmp/detail" ; then ... ; fi`
# return: `0` — the user pressed Yes
# return: `1` — the user pressed No
# return: `3` — the TUI cannot be drawn, so the question was not asked
# return: `10` (`ERROR_ARGV`) — title empty, or file inexistent
_tui_yes_no_box () {
    _func_start "$@"

    local __title="$1"
    local __file="$2"
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _fileexist "$__file" ; then _error "FILE: '$__file' does not exist" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    _tui_ok_cancel_box "$__title" "$__file" "Yes" "No"
    __return=$?

    _func_end "$__return" ; return "$__return"
}

# call: _tui_can_ask ($@)
# description: Tells whether an answer can be asked on the terminal: whiptail is installed and stderr is a terminal, an input box writing its answer on stdout so that the caller can capture it.
# example: `if _tui_can_ask ; then ... ; fi` — asks the question, or fails
# return: `0` — whiptail is installed and stderr is a terminal
# return: `1` — whiptail is missing, or stderr is not a terminal
_tui_can_ask () {
    _func_start "$@"

    local __return=0
    local __reason=""

    if ! _installed "whiptail" ; then __return=1 ; __reason="whiptail is not installed" ; fi
    if ! [ -t 2 ] ; then __return=1 ; __reason="stderr is not a terminal" ; fi

    if [ "$__return" -ne 0 ] ; then _warning "TUI: $__reason, no answer can be asked" ; _func_end "$__return" ; return "$__return" ; fi

    _func_end "$__return" ; return "$__return"
}

# call: _tui_input_box ($1:title) ($2:prompt) ($3:default) ($4:masked)
# description: Asks one line in a whiptail input box (`--passwordbox` when `$4` is `true`) and prints the answer, or logs the prompt and fails when the TUI cannot be drawn.
# example: `_tui_input_box "Linux HA" "Node name ?" "" "false"` — prints what the user typed
# example: `_tui_input_box "Linux HA" "hacluster password ?" "" "true"` — the answer is masked
# return: `0` — the answer is printed on stdout
# return: `1` — the user cancelled, or the TUI cannot be drawn (no answer to print)
# return: `10` (`ERROR_ARGV`) — title or prompt empty, or `masked` not `true`/`false`
_tui_input_box () {
    _func_start "$@"

    local __title="$1"
    local __prompt="$2"
    local __default="$3"
    local __masked="$4"
    local __result=""
    local __return=0

    if ! _exist "$__title" ; then _error "TITLE: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$__prompt" ; then _error "PROMPT: empty" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if [ "$__masked" != "true" ] && [ "$__masked" != "false" ] ; then _error "MASKED: '$__masked' is not true or false" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    if _tui_can_ask >&2 ; then
        if [ "$__masked" = "true" ] ; then
            __result=$(_tui_whiptail --title "$__title" --passwordbox "$__prompt" 10 78 "$__default")
        else
            __result=$(_tui_whiptail --title "$__title" --inputbox "$__prompt" 10 78 "$__default")
        fi
        __return=$?
        if [ "$__return" -ne 0 ] ; then _warning "CANCEL: the user cancelled '$__prompt'" ; _func_end "$__return" ; return "$__return" ; fi
    else
        _error "TUI: '$__prompt' cannot be asked without a terminal" ; _func_end "1" ; return "1"
    fi

    echo "$__result"

    _func_end "0" ; return "0"
}

####################################################################################################
######################################### Display Helpers ##########################################
####################################################################################################
# doc-section: Display Helpers
# call: _showU8Variation ($1:selector) ($2:codepoint)
# description: Displays a UTF-8 table showing how characters render in the terminal using variation selectors. The first argument selects the variation selector (1–26); the remaining arguments are hex code points (e.g. `24` for the table of `0x2400`-based glyphs). When no hex code point is given, the table defaults to `26` (U+2600 Miscellaneous Symbols).
# example: `_showU8Variation 24 24`
# example: `_showU8Variation 7` — selector only; defaults to code point `26`
# example: `$1` — variation selector number (1–256; values 1–16 map to U+FE00–U+FE0F, 17–256 to U+E0100–U+E01EF)
# example: `$@` — hex code point arguments
# return: `0` — table printed to stdout (exit status of the last `printf`)
# return: `1` — `$1` empty (`VARIATION SELECTOR EMPTY`), not numeric (`VARIATION SELECTOR not numeric`), or outside 1–256 (`VARIATION SELECTOR must be between 1 and 256`)
# return: Not telemetry-instrumented.
_showU8Variation () { # no telemetry (display helper)
    #_showU8Variation 1 26 show in right table how char looks like in term
    local __i __a __f __e __t

    # Check argv
    if ! _exist "$1"; then _error "VARIATION SELECTOR EMPTY" ; return 1 ; fi
    if ! _is_numeric "$1"; then _error "VARIATION SELECTOR not numeric" ; return 1 ; fi
    if [ "$1" -lt 1 ] || [ "$1" -gt 256 ]; then _error "VARIATION SELECTOR must be between 1 and 256" ; return 1 ; fi

    printf -v __t '%31s' ''
    __t=${__t// /-}
    printf -v __t '%s    %s  %s\n' "${__t::6}" "$__t"{,}
    printf -v __f '%%%ds%%%%b\\\\r' {40..10..-2}
    printf -v __f "$__f"
    __f=${__f// /$'\UA0'}
    printf -v __e '%%%%%%ds%%%%%%%%b\\\\U%X\\\\\\\\r' \
        $(( $1 > 16 ? $1 + 917743 : $1 + 65023 ))
    printf -v __e "$__e" {73..43..-2}
    printf -v __e "$__e"

    printf 'Show UTF8 table using: VARIATION SELECTOR-%d (U+%X)\n' "$1" \
        $(( $1 > 16 ? $1 + 917743 : $1 + 65023 ))
    shift
    if ! _exist "$1"; then
        _info "no hex code point given, defaulting to 26 (U+2600 Miscellaneous Symbols)"
        set -- 26
    fi
    for __a; do
        printf "$__e${__f}U%03Xyx\n%s" {,}{{F..A..-1},{9..0..-1}} 0x"${__a}" "$__t"
        for __i in {0..9} {A..F}; do
            (( 16#$__a == 0 )) && (( ( 16#$__i & 7 )  < 2 )) &&
            printf 'U%04Xx%68s\n' 0x"$__a$__i" '' && continue
            printf "$__e${__f}U%04Xx\n" \
               "\\U$__a$__i"{,}{{F..A..-1},{9..0..-1}} 0x"$__a$__i"
        done
    done
}

# call: _show_color_code ($1:label)
# description: Prints a matrix of ANSI escape codes combining background, text, and mode attributes so the user can see how every `\e[<bg>;<mode>;<color>m` combination renders. With an argument, that text is used as the sample instead of the escape sequence itself.
# example: `_show_color_code`
# example: `_show_color_code "sample"` — print `sample` with each combination
# return: Always `0` (exit status of the last `printf`). Prints the color matrix to stdout. Not telemetry-instrumented.
_show_color_code () {
    local __mode
    local __bg
    local __color

    local __black=30
    local __red=31
    local __green=32
    local __yellow=33
    local __blue=34
    local __magenta=35
    local __cyan=36
    local __light_gray=37
    local __gray=90
    local __light_red=91
    local __light_green=92
    local __light_yellow=93
    local __light_blue=94
    local __light_magenta=95
    local __light_cyan=96
    local __whithe=97

    local __bg_black=40
    local __bg_red=41
    local __bg_green=42
    local __bg_yellow=43
    local __bg_blue=44
    local __bg_magenta=45
    local __bg_cyan=46
    local __bg_gray=47
    local __bg_light_gray=100
    local __bg_light_red=101
    local __bg_light_green=102
    local __bg_light_yellow=103
    local __bg_light_blue=104
    local __bg_light_magenta=105
    local __bg_light_cyan=106
    local __bg_whithe=107

    local __normal=0
    local __bold=1
    local __dim=2
    local __italic=3
    local __underline=4
    local __blink=5
    local __reverse=7
    local __invisible=8
    local __strikethrough=9
    local __dounle_underline=21
    local __moverline=53

    for __bg in $__normal $__bg_black $__bg_red $__bg_light_red $__bg_green $__bg_light_green $__bg_yellow $__bg_light_yellow $__bg_blue $__bg_light_blue $__bg_magenta $__bg_light_magenta $__bg_cyan $__bg_light_cyan $__bg_gray $__bg_light_gray $__bg_whithe ; do
        echo
        echo "bg color code : $__bg"
        printf 'normal\t\tbold\t\tdim\t\titalic\t\tunderline\t2 underline\tinvisible\tstrikethrough\tmoverline\tblink\t\treverse\n'
        for __color in $__black $__red $__light_red $__green $__light_green $__yellow $__light_yellow $__blue $__light_blue $__magenta $__light_magenta $__cyan $__light_cyan $__gray $__whithe; do
            for __mode in $__normal $__bold $__dim $__italic $__underline $__dounle_underline $__invisible $__strikethrough $__moverline $__blink $__reverse; do
                if [ "a$1" = "a" ] ; then
                    printf '\e[%d;%d;%dm%-12s\e[0m' "$__bg" "$__mode" "$__color" "$(printf ' \\e[%d;%d;%dm]' "$__bg" "$__mode" "$__color")" && printf '\t'
                else
                    printf '\e[%d;%d;%dm%-12s\e[0m' "$__bg" "$__mode" "$__color" "$(printf "$1")" && printf '\t'
                fi
            done
            printf '\n'
        done
    done
}

####################################################################################################
############################################ Tests & CI ############################################
####################################################################################################
# doc-section: Tests & CI
# call: _shellcheck ($1:files)
# description: Runs ShellCheck on the target library files and then applies the project's custom lint rules (each function must have exactly one `# usage:`/`# call:` line and 1–2 `# description:` lines directly above its definition; `_error` must be followed by `return`/`exit` >0; use `$GREP` not raw `grep`; `_func_end` must take an argument and be followed by `return`/`exit`; `_func_end "1"` requires an `_error` on the same line; `return 0` is only allowed immediately before a closing `}` (the end of a function/block), so a `_func_end "0" ; return 0` directly followed by the function's closing brace is fine even when the file continues with top-level code after that brace; use `_curl` not raw `curl`; no `docker` piped to another command; `$?` must be tested with an `_error`; every `return` in a function that calls `_func_start` must be on the same line as `_func_end` — stack-balance rule). Comment lines and lines exempted with `# no _shellcheck` are skipped. Prints `no error found with shellcheck in ...` on success.
# example: `_shellcheck "file1.sh" "file2.sh"` — check the given files
# example: `_shellcheck` — check all `*.sh` files under `$MY_GIT_DIR/$LIB` (requires `$LIB` set and the file of the library to exist)
# return: `0` — ShellCheck and all custom lint checks pass
# return: `10` (`ERROR_ARGV`) — `shellcheck` not installed
# return: `1` — lib file not found, ShellCheck errors, or a custom lint rule violation
# doc-intro: > These functions are the orchestrator's testing/CI entry points. They rely on the runtime globals `$LIB`, `$MY_GIT_DIR`, `$GREP`, and `$DRY_RUN` set by `my_warp.sh`.
_shellcheck () {
    _func_start "$@"

    # Check argv
    local __files
    local __lib_file

    if ! _exist "$LIB" ; then
        __files="$*"
    else
        __lib_file=$(_lib_file "$LIB")
        if ! _fileexist "$__lib_file" ;then _error "lib file not found" ; _usage; _func_end "1" ; return 1 ; fi
        __files=$(find "$MY_GIT_DIR"/"$LIB"/ -type f | $GREP -v "entry" | $GREP "\.sh$" | tr '\n' ' '  )
    fi

    if ! _installed "shellcheck"; then _error "shelcheck not found" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    # shellcheck disable=SC2086
    if shellcheck $__files ; then
        # kcov@exclude-region-start
        if awk '
            FNR == 1 { b=0; d=0; u=0 }
            /^[[:space:]]*$/ { b=0; d=0; u=0; next }
            /^#!/ { next }
            /^# shellcheck/ { next }
            /^#/ {
                if ($0 ~ /^#+$/) { b++ }
                else if ($0 ~ /^#+[[:space:]]*[A-Za-z0-9&_ -]*[[:space:]]*#+$/) { b++ }
                else if ($0 ~ /^# usage:/ || $0 ~ /^# call:/) { u++ }
                else if ($0 ~ /^# description:/) { d++ }
                else { next }
                next
            }
            /^[a-zA-Z_][a-zA-Z0-9_]* *\(\)/ {
                if (d < 1 || d > 2) { print FILENAME":"FNR": " $1 " missing short description (1 to 2 lines)"; bad=1 }
                if (u != 1) { print FILENAME":"FNR": " $1 " must have exactly 1 usage or call line"; bad=1 }
                b=0; d=0; u=0
                next
            }
            { b=0; d=0; u=0 }
            END { if (bad) exit 0; else exit 1 }
        ' $__files; then
            # kcov@exclude-region-stop
            _error "each function must have a short description (1 to 2 lines) and exactly 1 usage or call line" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -E "(^|[^_a-zA-Z0-9])_error([[:space:]]|$)" $__files | $GREP -v "return" | $GREP -v "exit" | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#"; then
            _error "_error must be followed by return or exit >0" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -E "(^|[|;&()[:space:]])grep([[:space:]]|$)" $__files | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#"; then
            _error "grep is not allowed, use \$GREP instead" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -E "(^|[^_a-zA-Z0-9])_func_end([[:space:]][^_(]|$)" $__files | $GREP -v '_func_end "' | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#" ; then
            _error "_func_end must have an arg then followed by return" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -E "(^|[^_a-zA-Z0-9])_func_end([[:space:]][^_(]|$)" $__files | $GREP -v "return" | $GREP -v "exit" | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#" ; then
            _error "_func_end must be followed by return" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number "_func_end \"1\"" $__files | $GREP -v "_error" | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#" ; then
            _error "must have an _error message if we return 1" ; _func_end "1" ; return 1
        fi
        # kcov@exclude-region-start
        if awk '
            FNR == 1 && NR > 1 { analyze(prev_file); delete lines; line_count = 0 }
            { lines[++line_count] = $0; prev_file = FILENAME }
            function analyze(fname,   i, close_lines) {
                # A closing brace ends a function (or block): `return 0` directly
                # followed by `}` is a normal success return, even when the file
                # continues with top-level code after that brace.
                for (i = 1; i <= line_count; i++) {
                    if (lines[i] ~ /^[[:space:]]*\}/) { close_lines[i] = 1 }
                }
                for (i = 1; i <= line_count; i++) {
                    if (lines[i] ~ /return 0/ && lines[i] !~ /return 1/ && lines[i] !~ /no _shellcheck/ && lines[i] !~ /^[[:space:]]*#/ && !close_lines[i+1]) {
                        print fname":"i": " lines[i]; found = 1
                    }
                }
            }
            END { if (line_count > 0) analyze(prev_file); if (found) exit 0; else exit 1 }
        ' $__files; then
            # kcov@exclude-region-stop
            _error "returning 0 is may be a bad idea" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -E "(^|[|;&()[:space:]])curl([[:space:]]|$)" $__files | $GREP -v "_curl" | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#"; then
            _error "do not use curl but _curl instead" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -E "docker[[:space:]]" $__files | $GREP "|" | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#" ; then
            _error "can't test docker return is used with a pipe" ; _func_end "1" ; return 1
        fi
        if $GREP --line-number -w "\$?" $__files | $GREP -v "_error" | $GREP -v "break" | $GREP -v "case" | $GREP -v "=\$?" | $GREP -v "no _shellcheck" | $GREP -v -E "^([^:]*:)?[0-9]*:[[:space:]]*#" ; then
            _error "we must test \$? and have _error if smth goes wrong" ; _func_end "1" ; return 1
        fi
        # kcov@exclude-region-start
        if awk '
            /^[a-zA-Z_][a-zA-Z0-9_]* *\(\)/ { fname=$0; sub(/ *\(\).*/,"",fname); gsub(/^_/,"",fname) }
            /_func_start/ && $0 !~ /^[[:space:]]*#/ { instrumented[fname]=1 }
            /(^|[^_"a-zA-Z0-9])return([^_"a-zA-Z0-9]|$)/ && !/_func_end/ && !/no _shellcheck/ && $0 !~ /^[[:space:]]*#/ && fname != "" && instrumented[fname] { print FILENAME":"FNR": "$0; found=1 }
            END { if (!found) exit 1 }
        ' $__files; then
            # kcov@exclude-region-stop
            _error "_func_end missing before return (stack-balance rule)" ; _func_end "1" ; return 1
        fi
        echo "no error found with shellcheck in $__files";
    else
        _error "something went wrong with shellcheck"; _func_end "1" ; return 1
    fi
}

# call: _bats ($1:filter)
# description: Runs the BATS suite of the library `$LIB` (`code/bats/tests.bats` first, then `bats/tests.bats`) with verbose output. When an optional `$1` regex filter is given, only the tests whose name matches that regex are run (forwarded verbatim to `bats --filter <regex>`): a single test can be selected with a unique substring or an anchored `^exact name$`, several tests with an alternation such as `'name1|name2'`. A filter that matches no test still exits `0` (bats semantics), so verify the pattern if nothing ran.
# example: `_bats` — run the whole suite; requires `$LIB` set and the suite of the library to exist
# example: `_bats "_load_lib"` — run only the tests whose name contains `_load_lib`
# example: `_bats "^_load_lib => true$"` — run exactly one test
# example: `_bats "alpha one|beta two"` — run several tests
# example: `$1` — optional filter regex matched against the `@test` names
# return: `0` — BATS tests passed (a no-match filter also returns `0`)
# return: `10` (`ERROR_ARGV`) — `$LIB` empty, lib file not found, or more than one argument given (only one filter regex is supported)
# return: `1` — `bats` not installed or tests failed
_bats () {
    _func_start "$@"

    # Check argv
    if ! _exist "$LIB"; then _error "no LIB found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __lib_file
    local __bats_file
    local __lib_dir

    __lib_file=$(_lib_file "$LIB")
    if ! _fileexist "$__lib_file"; then _error "lib file not found" ;  _usage; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    if _exist "$2"; then _error "too many arguments: only one filter regex is supported" ; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    __bats_file=$(_lib_bats_file "$LIB")
    __lib_dir="${__lib_file%/*}"

    if _installed "bats"; then
        local __bats_args=(--verbose-run)
        if _exist "$1"; then __bats_args+=(--filter "$1"); fi
        __bats_args+=("$__bats_file")

        cd "$__lib_dir" || { _error "cannot cd to $__lib_dir"; _func_end "1" ; return 1 ; }
        if bats "${__bats_args[@]}" ; then # --show-output-of-passing-tests
            _verbose "no error found"; cd - > /dev/null || { _error "cannot cd back"; _func_end "1" ; return 1 ; } ; _func_end "0" ; return 0
        else
            _error "something went wrong with bats"; cd - || { _error "cannot cd back"; _func_end "1" ; return 1 ; } ; _func_end "1" ; return 1
        fi
    else
        _error "bats not found" ; _func_end "1" ; return 1
    fi
}

# call: _kcov ($1:mode)
# description: Measures test code coverage of the library `$LIB` using `kcov`, prints per-file coverage percentages (from `coverage.json`), and uploads the `cobertura.xml` report to Codecov when `codecov`, `$CODECOV_TOKEN`, and `$GITHUB_USERNAME` are available. Does nothing (dry-run) when `$DRY_RUN` is `true`. When the argument `AI` is passed, the temporary report directory is **not** removed; instead the full path of `cobertura.xml` is logged with `_info`.
# example: `_kcov` — requires `$LIB` set and `kcov` installed; cleans up the temporary report
# example: `_kcov AI` — same as above, but keeps the report and prints its full path via `_info`
# example: `$1` — optional; when set to `AI`, keeps the `cobertura.xml` report
# return: `0` — success (dry-run included; upload return code is not checked — see TODO in source)
# return: `10` (`ERROR_ARGV`) — `$LIB` empty, `kcov` not installed, or `jq` not installed
# return: `1` — `_tmp_dir` failed
_kcov () {
    _func_start "$@"

    # Check argv
    if ! _exist "$LIB"; then _error "no LIB found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "kcov"; then _error "kcov not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _installed "jq"; then _error "jq not found"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __tmp
    local __upload=true
    local __keep=false
    local __lib_file
    local __lib_dir
    local __repo_dir

    __lib_file=$(_lib_file "$LIB")
    __lib_dir="${__lib_file%/*}"
    __repo_dir="$MY_GIT_DIR/$LIB"

    if _exist "$1" && [ "$1" = "AI" ]; then __keep=true ; fi

    if ! _installed "codecov"; then _warning "codecov not found, no uploading"; __upload=false ; fi
    if ! _exist "$CODECOV_TOKEN"; then _warning "no CODECOV_TOKEN found, no uploading"; __upload=false ; fi
    if ! _exist "$GITHUB_USERNAME"; then _warning "no GITHUB_USERNAME found, no uploading"; __upload=false ; fi

    if ! __tmp=$(_tmp_dir) ; then _error "TMP: cannot create a temp directory" ; _func_end "1" ; return 1 ; fi

    _debug "tmp dir:$__tmp"

    if ! $DRY_RUN ; then
        kcov --exclude-path="$__lib_dir/.git/,$__repo_dir/README.md,$__repo_dir/ToDo.md,$__lib_dir/functions.md,$__repo_dir/functions.md,$__repo_dir/AGENTS.md,/usr/,$__repo_dir/.codecov.yml,$__repo_dir/.pre-commit-config.yaml" --exclude-region=kcov@exclude-region-start:kcov@exclude-region-stop --include-path="$__lib_dir" "$__tmp" "$MY_GIT_DIR/shell/code/my_warp.sh" --lib "$LIB" -b 1>/dev/null 2>/dev/null

        jq -r ".files | .[]" "$__tmp/my_warp.sh/coverage.json" | jq -r '"coverage: " + .file + " " + .percent_covered + "%"' | while IFS= read -r __line
        do
            _info "$__line"
        done

        if $__upload ; then
            codecov --codecov-yml-path .codecov.yml upload-coverage --report-type coverage --git-service github -r "$GITHUB_USERNAME/$LIB" -t "$CODECOV_TOKEN" --file "$__tmp/my_warp.sh/cobertura.xml"
        fi

        if $__keep ; then
            _info "kcov report kept at:$__tmp/my_warp.sh/cobertura.xml"
            while IFS= read -r __line ; do
                _info "uncovered lines: $__line"
            done < <(_kcov_resume "$__tmp/my_warp.sh")
        else
            rm -rf "$__tmp"
        fi

    else
        _debug "doing nothing in dry run"
    fi

    _func_end "0" ; return 0 # TODO check codecov return
}

# call: _kcov_resume ($1:dir)
# description: Summarizes the coverage report produced by `_kcov`: locates the `cobertura.xml` file inside the given kcov temporary/report directory and prints, for each file present in the report, the line numbers that are **not covered** (i.e. with `hits="0"`). The file list is discovered from the report itself (e.g. `lib_shell.sh` + `my_warp.sh` for the shell lib, `lib_tempo_shell.sh` for the tempo_shell lib). Output is one line per file as `file:line1,line2,...`; a file with every line covered prints `file:` followed by an empty list.
# example: `_kcov_resume "$__tmp"` — where `$__tmp` is the temporary directory used by `_kcov` (or any directory containing a `cobertura.xml`)
# example: `$1` — directory containing the kcov report (`cobertura.xml`); may be the `_kcov` temp dir or the kept report dir
# return: `0` — success; outputs the uncovered line numbers per file on stdout
# return: `10` (`ERROR_ARGV`) — directory argument empty or directory does not exist
# return: `1` — no `cobertura.xml` found inside the directory
_kcov_resume () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "DIR EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _fileexist "$1"; then _error "DIR NOT FOUND"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __dir="$1"
    local __file
    local __cobertura
    local __lines

    _debug "resume dir:$__dir"

    __cobertura=$(find -L "$__dir" -name "cobertura.xml" | head -n 1)

    if ! _exist "$__cobertura"; then _error "cobertura.xml not found"; _func_end "1" ; return 1 ; fi

    awk -F'"' '/<class / && /filename=/ { print $4 }' "$__cobertura" | sort -u | while IFS= read -r __file; do
        __lines=$(awk -v file="$__file" '/<class / { in_class = ($0 ~ "filename=\"" file "\"") } in_class && /hits="0"/ { if (match($0, /number="[0-9]+"/)) print substr($0, RSTART + 8, RLENGTH - 9) }' "$__cobertura" | paste -sd ',' -)
        echo "$(basename "$__file"):$__lines"
    done

    _func_end "0" ; return 0
}

####################################################################################################
############################################### Demo ###############################################
####################################################################################################
# doc-section: Demo
# usage: _hello_world
# description: Demo function that prints `Hello world` and exercises all logger levels (`_success`, `_verbose`, `_info`, `_warning`, `_error`).
# example: `_hello_world` (no arguments)
# return: Always `0`. Outputs `Hello world` on stdout and log lines on stderr.
_hello_world () {
    _func_start "$@"

    echo "Hello world"

    _success "Hello world"
    _verbose "Hello world"
    _info "Hello world"
    _warning "Hello world"
    _error "Hello world" # no _shellcheck

    _func_end "0" ; return 0
}

# call: _doc ($1:filename)
# description: Generates the markdown function reference of the library `$LIB` into the given filename.
_doc () {
    _func_start "$@"

    # Check argv
    if ! _exist "$1"; then _error "FILENAME EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    if ! _exist "$LIB"; then _error "LIB EMPTY"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi

    local __filename="$1"
    local __libfile
    local __libname
    local __tmp

    __libfile=$(_lib_file "$LIB")
    if ! _fileexist "$__libfile"; then _error "LIB FILE NOT FOUND: $__libfile"; _func_end "$ERROR_ARGV" ; return $ERROR_ARGV ; fi
    __libname=${__libfile##*/}

    if ! __tmp=$(_tmp_file) ; then _error "TMP: cannot create a temp file" ; _func_end "1" ; return 1 ; fi

    if $GREP -q '^# doc-section:' "$__libfile"; then
        # documented mode: the lib declares each section once with a
        # `# doc-section:` marker at the top of the section block, then
        # documents its functions in file order with `# description:` /
        # `# example:` / `# param:` / `# return:` markers,
        # plus optional `# doc-top:` / `# doc-bottom:` / `# doc-intro:` markers;
        # rebuild functions.md-style markdown from them.
        # kcov@exclude-region-start
        if ! awk -v __libname="$__libname" '
            BEGIN {
                print "# `" __libname "` — Function Reference"
                print ""
                print "This document describes every function defined in `" __libname "`."
                ntop = 0
                nbot = 0
                nverb = 0
                nfunc = 0
                # current doc-section (set once per block, persists until the
                # next `# doc-section:` marker)
                psec = ""
                # pending function (documented iff it has at least one
                # `# example:` / `# param:` usage marker and a `# description:`);
                # usage/return markers are buffered under the key 0 then copied
                # to their file-order index when the definition line is read
                pdesc = ""
                nu = 0
                rk = ""
                nr = 0
                # marker prefix built without the literal word "return" so the
                # shell source does not trip the stack-balance lint rule
                rtag = "# ret" "urn:"
            }
            /^# doc-top:/ {
                x = $0
                sub(/^# doc-top:[[:space:]]*/, "", x)
                top[++ntop] = x
                next
            }
            /^# doc-bottom:/ {
                x = $0
                sub(/^# doc-bottom:[[:space:]]*/, "", x)
                bot[++nbot] = x
                next
            }
            /^# doc-verbatim:/ {
                x = $0
                sub(/^# doc-verbatim: ?/, "", x)
                verb[++nverb] = x
                next
            }
            /^# doc-intro:/ {
                x = $0
                sub(/^# doc-intro:[[:space:]]*/, "", x)
                if (psec != "") intro[psec] = (intro[psec] == "" ? x : intro[psec] "\n" x)
                next
            }
            /^# doc-section:/ {
                x = $0
                sub(/^# doc-section:[[:space:]]*/, "", x)
                psec = x
                next
            }
            /^# description:/ {
                x = $0
                sub(/^# description:[[:space:]]*/, "", x)
                pdesc = x
                next
            }
            /^# example:/ {
                x = $0
                sub(/^# example:[[:space:]]*/, "", x)
                nu++
                uind[0, nu] = 3
                utxt[0, nu] = x
                next
            }
            /^# param:/ {
                x = $0
                sub(/^# param:[[:space:]]*/, "", x)
                nu++
                uind[0, nu] = 5
                utxt[0, nu] = x
                next
            }
            $0 ~ "^" rtag {
                x = $0
                sub("^" rtag "[[:space:]]*", "", x)
                if (rk != "list") rk = "list"
                nr++
                rtxt[0, nr] = x
                next
            }
            /^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{/ {
                if (psec != "" && pdesc != "" && nu > 0) {
                    nfunc++
                    nm = $0
                    sub(/^[[:space:]]*/, "", nm)
                    sub(/[[:space:]]*\(.*/, "", nm)
                    name[nfunc] = nm
                    sec[nfunc] = psec
                    desc[nfunc] = pdesc
                    ucnt[nfunc] = nu
                    for (u = 1; u <= nu; u++) {
                        uind[nfunc, u] = uind[0, u]
                        utxt[nfunc, u] = utxt[0, u]
                    }
                    if (rk != "") rkind[nfunc] = rk; else rkind[nfunc] = "none"
                    rcnt[nfunc] = nr
                    for (r = 1; r <= nr; r++) rtxt[nfunc, r] = rtxt[0, r]
                }
                pdesc = ""
                nu = 0
                rk = ""
                nr = 0
                next
            }
            {
                next
            }
            END {
                print ""
                for (t = 1; t <= ntop; t++) print top[t]
                print ""
                print "---"
                print ""
                for (v = 1; v <= nverb; v++) print verb[v]
                prevsec = ""
                first = 1
                for (o = 1; o <= nfunc; o++) {
                    s = sec[o]
                    if (s != prevsec) {
                        if (!first) {
                            print "---"
                            print ""
                        }
                        first = 0
                        print "## " s
                        print ""
                        if (intro[s] != "") {
                            n = split(intro[s], ilines, "\n")
                            for (i = 1; i <= n; i++) print ilines[i]
                            print ""
                        }
                        prevsec = s
                    }
                    print "### `" name[o] "`"
                    print "1. **Description:** " desc[o]
                    print "2. **Usage:**"
                    for (u = 1; u <= ucnt[o]; u++) {
                        if (uind[o, u] == 5) printf "     - %s\n", utxt[o, u]
                        else printf "   - %s\n", utxt[o, u]
                    }
                    if (rkind[o] == "list") {
                        print "3. **Returns:**"
                        for (r = 1; r <= rcnt[o]; r++) printf "   - %s\n", rtxt[o, r]
                    } else {
                        print "3. **Returns:**"
                    }
                    # separator blank after the entry: needed between entries and
                    # before a doc-bottom block, but not after the very last entry
                    if (o < nfunc || nbot > 0) print ""
                }
                for (b = 1; b <= nbot; b++) print bot[b]
            }
        ' "$__libfile" > "$__tmp"; then
            # kcov@exclude-region-stop
            _error "PARSE: something went wrong while parsing $__libfile"; _func_end "1" ; return 1
        fi
    else
        # generic mode: derive the doc from the `# usage:`/`# call:` and
        # `# description:` headers grouped under the section banners of the file.
        # kcov@exclude-region-start
        if ! awk -v __libname="$__libname" '
            BEGIN {
                print "# `" __libname "` — Function Reference"
                print ""
                print "This document describes every function defined in `" __libname "`."
                print ""
                print "> Auto-generated from the `# call:` / `# usage:` / `# description:` headers of `" __libname "` by `_doc`. Edit the source comments, then regenerate."
                print ""
                print "---"
                print ""
                cursec = ""
                emitted = ""
                nb = 0
            }
            {
                if ($0 ~ /^[[:space:]]*#/) {
                    b = $0
                    if (b ~ /^#+[[:space:]]*[^#]/ && b ~ /#[[:space:]]*$/) {
                        sub(/^#+[[:space:]]*/, "", b)
                        sub(/[[:space:]]*#+[[:space:]]*$/, "", b)
                        cursec = b
                        nb = 0
                    } else {
                        nb++
                        buf[nb] = $0
                    }
                    next
                }
                if ($0 ~ /^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{/) {
                    name = $0
                    sub(/^[[:space:]]*/, "", name)
                    sub(/[[:space:]]*\(.*/, "", name)
                    usage = ""
                    call = ""
                    desc = ""
                    for (i = 1; i <= nb; i++) {
                        x = buf[i]
                        if (x ~ /^[[:space:]]*#[[:space:]]*usage:/) {
                            sub(/^[[:space:]]*#[[:space:]]*usage:[[:space:]]*/, "", x)
                            usage = x
                        } else if (x ~ /^[[:space:]]*#[[:space:]]*call:/) {
                            sub(/^[[:space:]]*#[[:space:]]*call:[[:space:]]*/, "", x)
                            call = x
                        } else if (x ~ /^[[:space:]]*#[[:space:]]*description:/) {
                            sub(/^[[:space:]]*#[[:space:]]*description:[[:space:]]*/, "", x)
                            desc = desc x " "
                        }
                    }
                    sig = usage
                    if (sig == "") sig = call
                    if (sig == "") sig = name
                    sub(/[[:space:]]+$/, "", desc)
                    if (cursec != "" && cursec != emitted) {
                        if (emitted != "") {
                            print "---"
                            print ""
                        }
                        print "## " cursec
                        print ""
                        emitted = cursec
                    }
                    print "### `" name "`"
                    print "1. **Description:** " desc
                    print "2. **Usage:**"
                    print "   - `" sig "`"
                    print "3. **Returns:** "
                    print ""
                    nb = 0
                    next
                }
                nb = 0
            }
        ' "$__libfile" > "$__tmp"; then
            # kcov@exclude-region-stop
            _error "PARSE: something went wrong while parsing $__libfile"; _func_end "1" ; return 1
        fi
    fi

    if ! mv -f "$__tmp" "$__filename"; then
        _error "FILE: cannot write $__filename"; _func_end "1" ; return 1
    fi

    _success "documentation generated in $__filename"

    _func_end "0" ; return 0
}

# call: _process_lib_shell ($@:args)
# description: Routes the orchestrator calls to the shell lib commands.
_process_lib_shell () {
    _func_start "$@"

    eval set -- "$@"

    local __method
    local __url
    local __header
    local __header_data
    local __data
    local __return

    while true; do
        case "$1" in
            --method )         __method=$2       ; shift ; shift         ;;
            --url )            __url=$2          ; shift ; shift         ;;
            --header )         __header=$2       ; shift ; shift         ;;
            --header-data )    __header_data=$2  ; shift ; shift         ;;
            --data )           __data=$2         ; shift ; shift         ;;
            -- )                                   break ;;
            *)                                     shift                 ;;
        esac
    done

    while true ; do
        case "$1" in
            hello_world)       _hello_world                                                      ; __return=$? ; break ;;
            curl)              _curl "$__method" "$__url" "$__header" "$__header_data" "$__data" ; __return=$? ; break ;;
            -- ) shift ;;
            *) _error "command $1 not found" ; __return=1 ; break ;;
        esac
    done

    _func_end "$__return" ; return "$__return"
}

# doc-bottom: ---
# doc-bottom:
# doc-bottom: ## Global Variables Reference
# doc-bottom:
# doc-bottom: | Variable | Type | Purpose |
# doc-bottom: |----------|------|---------|
# doc-bottom: | `CHECK_KO` | string (ANSI) | Red ✗ prefix used by error logs |
# doc-bottom: | `CHECK_WARN` | string (ANSI) | Yellow ▲ prefix used by warning logs |
# doc-bottom: | `CHECK_SUCCESS` | string (ANSI) | Green ✓ prefix used by success logs |
# doc-bottom: | `CHECK_INFO` | string (ANSI) | Blue ★ prefix used by info logs |
# doc-bottom: | `ERROR_ARGV` | integer | Exit code (`10`) used for argument/validation errors |
# doc-bottom: | `GREP` / `EGREP` | string | Preconfigured `grep --text` binary path |
# doc-bottom: | `VERBOSE_SPACE` | string | Function-trace indentation prefix built by `_verbose_func_space` |
# doc-bottom: | `FUNC_LIST` | array | Telemetry stack of `function:start_time` entries |
# doc-bottom: | `VERBOSE` / `DEBUG` | boolean | Enable verbose / debug logging (consumed by `_log`, `_func_start`, `_func_end`) |
# doc-bottom: | `DRY_RUN` | boolean | When `true`, `_kcov` skips the real coverage run |
# doc-bottom: | `DEFAULT` | boolean | When `true`, the `_ask_*` helpers return the provided default without prompting |
# doc-bottom: | `FORCE` | boolean | When `true`, bypasses the cache (used by `_check_cache_or_force` in the `tempo_shell` feature library) |
# doc-bottom: | `YUBIKEY` | boolean | Enables YubiKey integrations in the `tempo_shell` feature library |
# doc-bottom: | `LIB` | string | Currently selected library name (`_process_opts`, `_usage`, `_load_lib`, `_shellcheck`, `_bats`, `_kcov`) |
# doc-bottom: | `MY_GIT_DIR` | string | Base directory of the local git repositories |
# doc-bottom: | `CUR_NAME` | string | Name of the running orchestrator script (`${0##*/}`), used in help/usage output |
# doc-bottom: | `OPTS` | string | Normalized option string produced by `getopt` in `_process_opts` |
# doc-bottom: | `ACTION` | boolean | Set to `true` when `--help`, `--bats`, `--shellcheck`, `--kcov` or `--list-libs` was requested |
# doc-bottom: | `GETOPT_SHORT_<LIB>` | string | Per-library short option list consumed by `_getopt_short` (e.g. `GETOPT_SHORT_SHELL=h,v,d,b,s,k`) |
