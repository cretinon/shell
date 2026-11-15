# `lib_shell.sh` — Function Reference

This document describes every function defined in `lib_shell.sh`.

> **General conventions**
> - Functions whose name starts with a single underscore (e.g. `_info`) are library functions.
> - Functions ending with `() {` and implementing telemetry call `_func_start` / `_func_end`; the telemetry functions themselves (`_func_start`, `_func_end`, `_log`, `_verbose_func_space`), the logger helpers and the notification helpers do not, for recursion reasons.
> - Many helpers accept their input either as arguments or via stdin (piped). When no argument is given, stdin is used.
> - Exit code `0` means success, non-zero means failure

---

## Logger & Output Helpers

### `_echoerr`
1. **Description:** Prints a message to standard error (stderr), with `echo -e` so escape sequences are interpreted.
2. **Usage:**
   - `_echoerr "message"`
   - `_echoerr $@`
3. **Returns:**
   - Always `0` (exit status of `echo`).

### `_verbose_func_space`
1. **Description:** Builds the global `VERBOSE_SPACE` string by concatenating the function names stored in `FUNC_LIST`, producing an indentation/trace prefix like ` func1 > func2 >`.
2. **Usage:**
   - `_verbose_func_space` (no arguments; relies on the global `FUNC_LIST` array)
3. **Returns:**
   - Always `0`. Sets the global variable `VERBOSE_SPACE`.

### `_func_start`
1. **Description:** Telemetry hook called at the entry point of every instrumented library function. Records the caller's name and a start timestamp (seconds.nanoseconds) into the global `FUNC_LIST` array. When `DEBUG` is enabled, logs the start and, if `VERBOSE` is enabled, logs each argument (`$1`, `$2`, ...) or `no args`.
2. **Usage:**
   - `_func_start "$@"` (pass through the calling function's arguments)
3. **Returns:**
   - Always `0`. Side effect: appends `caller:start_time` to `FUNC_LIST`, sets `VERBOSE_SPACE`.

### `_func_end`
1. **Description:** Telemetry hook called before returning from an instrumented function. Pops the last entry from `FUNC_LIST`, computes the elapsed duration in nanoseconds via `_timediff`, and, when `DEBUG` is enabled, logs an `End` (or `End - returning:<code> - in <duration>ns`) message.
2. **Usage:**
   - `_func_end` — plain end
   - `_func_end "0"` — end reporting a return code, e.g. `_func_end "$return_code"`
3. **Returns:**
   - Always `0`. Side effect: removes the last element of `FUNC_LIST`.

### `_error`
1. **Description:** Logs a message at the **ERROR** level with a red ✗ check prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
2. **Usage:**
   - `_error "message"`
3. **Returns:**
   - `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).

### `_warning`
1. **Description:** Logs a message at the **WARNING** level with a yellow ▲ prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
2. **Usage:**
   - `_warning "message"`
3. **Returns:**
   - `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).

### `_success`
1. **Description:** Logs a message at the **SUCCESS** level with a green ✓ prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
2. **Usage:**
   - `_success "message"`
3. **Returns:**
   - `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).

### `_info`
1. **Description:** Logs a message at the **INFO** level with a blue ★ prefix, and mirrors it into the journal when the global `SYSLOG` is `true`.
2. **Usage:**
   - `_info "message"`
3. **Returns:**
   - `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).

### `_debug`
1. **Description:** Logs a message at the **DEBUG** level (no colored prefix). Output is suppressed unless the global `DEBUG` variable is `true`, but it is mirrored into the journal whenever `SYSLOG` is `true`.
2. **Usage:**
   - `_debug "message"`
3. **Returns:**
   - `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).

### `_verbose`
1. **Description:** Logs a message at the **VERBOSE** level (no colored prefix). Output is suppressed unless the global `VERBOSE` variable is `true`, but it is mirrored into the journal whenever `SYSLOG` is `true`.
2. **Usage:**
   - `_verbose "message"`
3. **Returns:**
   - `0` — logs the message (relies on `_log`); when `SYSLOG` is `true`, forwards the status of `_syslog` instead (`10` for a journal field line over 4095 bytes, `3` when `logger` fails).

### `_verbose_file`
1. **Description:** Dumps the content of a file to stderr between `--- dump file start ---` / `--- dump file end ---` markers. The markers are always logged at VERBOSE level; the actual file content is only printed when `$VERBOSE` is `true`.
2. **Usage:**
   - `_verbose_file "/path/to/file"`
   - `$1` — path of the file to dump
3. **Returns:**
   - `0` — file exists (dumped when `VERBOSE=true`)
   - `1` — file does not exist (logs `can verbose $1, not exist`)

### `_log`
1. **Description:** Core logger used by `_error`, `_warning`, `_success`, `_info`, `_debug`, `_verbose`. Formats the message with level, color, date, and function trace (`VERBOSE_SPACE`), and prints to stderr. Suppresses DEBUG/VERBOSE messages when the corresponding flags are off.
2. **Usage:**
   - `_log "<level>" "<color-ansi>" "<message>"`
     - `$1` — level string, e.g. `ERROR  `, `WARNING`, `INFO   `
     - `$2` — ANSI color code, e.g. `\033[0;31m`
     - `$3` — message
3. **Returns:**
   - Always `0`.

### `_severity_number`
1. **Description:** Validates a severity text against the 24 standard OTLP severity names (`TRACE` to `FATAL`, each with an optional `2`, `3` or `4` suffix, upper case) and echoes its OTLP severity number; any other text yields `17`, the `ERROR` number.
2. **Usage:**
   - `_severity_number "INFO"` — outputs `9`.
   - `_severity_number "FATAL4"` — outputs `24`.
   - `_severity_number "info"` — outputs `17`, the `ERROR` fallback.
     - `$1` — severity text: `TRACE`, `DEBUG`, `INFO`, `WARN`, `ERROR` or `FATAL`, each with an optional `2`, `3` or `4` suffix, upper case only; any other text is treated as `ERROR`
3. **Returns:**
   - `0` — success; outputs the OTLP severity number (`1` to `24`) on stdout
   - `1` — `$1` empty

### `_syslog`
1. **Description:** Writes one notification to the local journal as a journald-native entry (`logger --journald`), carrying the title, the message, the severity mapped to a syslog priority and the service as `SYSLOG_IDENTIFIER`, and does nothing but return `0` unless the global `SYSLOG` is `true`. Prints nothing on success.
2. **Usage:**
   - `_syslog "Backup done" "3 VMs protected" "INFO" "shell"` — writes `MESSAGE`, `PRIORITY=6`, `SYSLOG_IDENTIFIER=shell`, `EVENT_TYPE=notification` and `NOTIFICATION_TITLE=Backup done`.
   - `_syslog "Disk full" "/var at 98%"` — severity defaults to `INFO`, service to `service undefined`.
     - `$1` — notification title (`NOTIFICATION_TITLE` field); a newline is refused
     - `$2` — log body (`MESSAGE` field); its lines become as many `MESSAGE` fields, which `logger` merges back into one value with the newlines kept
     - `$3` — optional severity, one of the 24 standard OTLP names in upper case (default `INFO`; any other text is treated as `ERROR`); it sets the syslog `PRIORITY` that the fleet turns into `level`
     - `$4` — optional `SYSLOG_IDENTIFIER`, the name of the emitter (default `service undefined`); a newline is refused
3. **Returns:**
   - `0` — success; nothing is printed on stdout, and it is also returned, writing nothing, when `SYSLOG` is not `true`
   - `10` (`ERROR_ARGV`) — a newline in `$1`/`$4`, or a field line longer than the 4095 bytes the structured readers of the journal and the collector that ships it hand over (the journal file keeps a longer field, but the collector drops the field and `journalctl -o json` renders it as null)
   - other — any `logger` exit code forwarded

---

## Validation Primitives

### `_exist`
1. **Description:** Checks whether the first argument is a non-empty string (presence check).
2. **Usage:**
   - `_exist "$var"` — true if `$var` is non-empty
3. **Returns:**
   - `0` — argument is non-empty
   - `1` — argument is empty/not present

### `_fileexist`
1. **Description:** Checks whether the file or path given as `$1` exists on disk.
2. **Usage:**
   - `_fileexist "/path/to/file"`
3. **Returns:**
   - `0` — path exists
   - `1` — path does not exist

### `_remotefileexist`
1. **Description:** Same existence check as `_fileexist` but designed for NFS/remote files: it uses `timeout 1 stat -t "$1"` so a hanging filesystem answers within 1 second instead of blocking.
2. **Usage:**
   - `_remotefileexist "/path/to/remote/file"`
   - `$1` — path to check
3. **Returns:**
   - `0` — path exists (stat returned `0`)
   - `1` — path does not exist, or the check timed out after 1 second (stat returned `124`)

### `_func_exist`
1. **Description:** Checks whether a shell function with the given name is defined.
2. **Usage:**
   - `_func_exist "_func_exist"`
   - `$1` — function name to look up
3. **Returns:**
   - `0` — a function with that name exists (`type -t` returns `function`)
   - `1` — no such function (or `$1` empty)

### `_installed`
1. **Description:** Checks whether a command/binary is available in `PATH`.
2. **Usage:**
   - `_installed "curl"`
3. **Returns:**
   - `0` — command found
   - `1` — command not found

---

## Working Directory Helpers

### `_working_dir`
1. **Description:** Prints the basename of the current working directory.
2. **Usage:**
   - `_working_dir` (no arguments)
3. **Returns:**
   - Always `0`. Outputs the directory basename on stdout.

### `_working_dir_count_file`
1. **Description:** Counts files in the current directory (depth 1). With an argument, counts only files matching the given name pattern.
2. **Usage:**
   - `_working_dir_count_file` — count all files
   - `_working_dir_count_file "*.conf"` — count files matching pattern
3. **Returns:**
   - Always `0`. Outputs the file count on stdout.

### `_working_dir_count_dir`
1. **Description:** Counts directories in the current directory (depth 1). With an argument, counts only directories matching the given name pattern.
2. **Usage:**
   - `_working_dir_count_dir` — count all directories
   - `_working_dir_count_dir "build*"` — count directories matching pattern
3. **Returns:**
   - Always `0`. Outputs the directory count on stdout.

### `_working_dir_list_dir_by_creation_date`
1. **Description:** Lists directories in the current directory (depth 1) sorted by their creation date.
2. **Usage:**
   - `_working_dir_list_dir_by_creation_date` (no arguments)
3. **Returns:**
   - Always `0`. Outputs one directory path per line, sorted by creation time.

---

## Temporary Files & Random Generation

### `_tmp_file`
1. **Description:** Prints a pseudo-random temporary file path `/tmp/<script>/<script><function>.<random>`, creating the `/tmp/<script>` directory and the file when they do not exist.
2. **Usage:**
   - `_tmp_file` (no arguments; must be called from inside a function)
3. **Returns:**
   - `0` — success; prints the temp file path on stdout
   - `1` — called outside a function (logs `FUNCNAME: we'r not in a function, weird`)
   - `1` — `$0` does not resolve to a script name (logs `SCRIPT: cannot resolve $0`)
   - `1` — the `/tmp/<script>` directory cannot be created (logs `DIR: cannot create ...`)
   - `1` — the file cannot be created (logs `FILE: cannot create ...`)

### `_tmp_dir`
1. **Description:** Prints a pseudo-random temporary directory path `/tmp/<script>/<script><function>.<random>`, creating it (and the `/tmp/<script>` directory) when it does not exist.
2. **Usage:**
   - `_tmp_dir` (no arguments; must be called from inside a function)
3. **Returns:**
   - `0` — success; prints the temp directory path on stdout
   - `1` — called outside a function (logs `FUNCNAME: we'r not in a function, weird`)
   - `1` — `$0` does not resolve to a script name (logs `SCRIPT: cannot resolve $0`)
   - `1` — the directory cannot be created (logs `DIR: cannot create ...`)

### `_gen_rand`
1. **Description:** Generates a random alphanumeric string (uppercase letters and digits, excluding `I`, `O`, `S`) from `/dev/urandom`.
2. **Usage:**
   - `_gen_rand` — default: blocks of `4`, separator `-`, max `29` chars
   - `_gen_rand 8` — 8-char blocks
   - `_gen_rand 8 "."` — 8-char blocks joined with `.`
   - `_gen_rand 8 "." 12` — truncated to 12 chars
   - `$1` — block width (default `4`)
   - `$2` — block separator (default `-`)
   - `$3` — maximum output length (default `29`)
3. **Returns:**
   - Always `0`. Outputs the random string on stdout.

### `_gen_pin`
1. **Description:** Generates a random numeric PIN from `/dev/urandom`.
2. **Usage:**
   - `_gen_pin` — default length `6`
   - `_gen_pin 8` — 8-digit PIN
   - `$1` — length (default `6`)
3. **Returns:**
   - Always `0`. Outputs the PIN on stdout.

### `_gen_uuid`
1. **Description:** Generates a UUID using the `uuidgen` command.
2. **Usage:**
   - `_gen_uuid` (no arguments; requires `uuidgen` installed)
3. **Returns:**
   - `0` — success; outputs the UUID on stdout
   - `10` (`ERROR_ARGV`) — `uuidgen` not installed

---

## Crypt

### `_gpg_bin`
1. **Description:** Resolves the GnuPG binary from `GPG` (default `gpg`) and checks it is usable.
2. **Usage:**
   - `_gpg_bin` — outputs `gpg` or `/usr/bin/gpg`
3. **Returns:**
   - `0` — the binary is usable; outputs its name/path on stdout
   - `10` (`ERROR_ARGV`) — no usable `gpg` binary found

### `_gpg_decrypt`
1. **Description:** Decrypts an OpenPGP file with GnuPG into `$2` (mode `600`) without ever echoing its content, and fails when GnuPG fails: the caller must not fall back to the original file. `$3`, when given, is the passphrase handed to GnuPG on stdin so it never prompts; without it GnuPG asks the passphrase on the terminal.
2. **Usage:**
   - `_gpg_decrypt "/root/git/tofu/terraform.tfvars.gpg" "/tmp/tofu-varfile.A1b2C3"` — passphrase asked on the terminal
   - `_gpg_decrypt "/root/git/tofu/terraform.tfvars.gpg" "/tmp/tofu-varfile.A1b2C3" "$PASS"` — non-interactive
3. **Returns:**
   - `0` — the file was decrypted into `$2`
   - `10` (`ERROR_ARGV`) — `$2` empty, `$1` missing/not a file, or no usable `gpg` binary
   - `1` — GnuPG could not decrypt (wrong/refused passphrase, missing key, corrupt file)

### `_gpg_encrypt`
1. **Description:** Encrypts a file with GnuPG using a passphrase (`--symmetric`, AES256) into `$2` (mode `600`): without `$3` the passphrase is asked on the terminal, with it the passphrase is handed to GnuPG on stdin so no prompt ever appears. In both cases no keyring, agent or pinentry program is involved.
2. **Usage:**
   - `_gpg_encrypt "/root/git/tofu/terraform.tfvars" "/root/git/tofu/terraform.tfvars.gpg"` — passphrase asked on the terminal
   - `_gpg_encrypt "/root/git/tofu/terraform.tfvars" "/root/git/tofu/terraform.tfvars.gpg" "$PASS"` — non-interactive
3. **Returns:**
   - `0` — the file was encrypted into `$2`
   - `10` (`ERROR_ARGV`) — `$2` empty, `$1` missing/not a file, or no usable `gpg` binary
   - `1` — GnuPG could not encrypt (passphrase refused, cancelled, ...)

---

## Process Options & Orchestrator Helpers

> These functions implement the orchestrator's CLI parsing, usage display, and library loading. They rely on the runtime globals `$MY_GIT_DIR`, `$LIB`, `$CUR_NAME`, `$OPTS`, and the per-lib `GETOPT_SHORT_<LIB>` variables set up by `my_warp.sh`.

### `_process_opts`
1. **Description:** Parses the command-line arguments with `getopt` (short options from `_getopt_short`, long options from `_getopt_long`), sets the matching global flags (`VERBOSE`, `DEBUG`, `DRY_RUN`, `DEFAULT`, `FORCE`, `YUBIKEY`, `LIB`, `ACTION`), and dispatches the `--help`, `--list-libs`, `--bats`, `--shellcheck`, and `--kcov` actions.
2. **Usage:**
   - `_process_opts "$@"`
3. **Returns:**
   - `0` — options parsed and the requested action succeeded
   - `1` — bad/missing argument, or one of the dispatched actions failed

### `_getopt_short`
1. **Description:** Builds the short option string for `getopt` by concatenating the `GETOPT_SHORT_<LIB>` variable of every installed library (e.g. `GETOPT_SHORT_SHELL=h,v,d,b,s,k`), joined with commas.
2. **Usage:**
   - `_getopt_short` (no arguments; requires `MY_GIT_DIR` and `_get_installed_libs`)
3. **Returns:**
   - Always `0`. Outputs the short option list on stdout (e.g. `h,v,d,b,s,k`).

### `_getopt_long`
1. **Description:** Builds the long option string for `getopt` from the `# usage` comment lines of every installed library plus the built-in options (`debug,verbose,help,list-libs,bats,shellcheck,kcov,dry-run,default,force,yubikey`, the `lib:` placeholder, and each library name).
2. **Usage:**
   - `_getopt_long` (no arguments; requires `MY_GIT_DIR` and `_get_installed_libs`)
3. **Returns:**
   - Always `0`. Outputs the long option list on stdout.

### `_usage`
1. **Description:** Prints the orchestrator usage. Without `$LIB`, prints the generic help; with `$LIB` set, calls the optional `_usage_$LIB` function and lists every `# usage` line of the library as `$CUR_NAME --lib $LIB <command>`.
2. **Usage:**
   - `_usage`
   - `_usage` with `$LIB` set (e.g. via `./my_warp.sh --lib shell -h`)
3. **Returns:**
   - `0` — usage displayed
   - `1` — `$LIB` is set but the file of the library does not exist (`No such LIB`)

### `_load_libs`
1. **Description:** Sources `lib_shell.sh` (itself) and then every installed library found by `_get_installed_libs`, each one through `_lib_file`.
2. **Usage:**
   - `_load_libs` (no arguments; requires `MY_GIT_DIR`)
3. **Returns:**
   - Always `0` (unless a `source` fails). Not telemetry-instrumented.

### `_load_lib`
1. **Description:** Sources a single library, resolved by `_lib_file` (`code/lib_<lib>.sh` first, then `lib_<lib>.sh`).
2. **Usage:**
   - `_load_lib "shell"`
   - `$1` — library name
3. **Returns:**
   - `0` — library sourced successfully
   - `10` (`ERROR_ARGV`) — `$1` empty (`LIB EMPTY`) or the file of the library does not exist

### `_load_conf`
1. **Description:** Sources a configuration file. If a `my_<basename>` variant exists next to it (e.g. `my_my_warp.conf`), that one is sourced instead of the original.
2. **Usage:**
   - `_load_conf "/path/to/conf/file"`
   - `$1` — path of the configuration file
3. **Returns:**
   - `0` — configuration sourced
   - `10` (`ERROR_ARGV`) — `$1` empty (`CONF EMPTY`) or the file does not exist

### `_get_installed_libs`
1. **Description:** Lists the names of all installed libraries, i.e. every directory under `$MY_GIT_DIR` that contains a matching `lib_<dir>.sh` file, in the `code/` layout (`code/lib_<dir>.sh`) or in the root one.
2. **Usage:**
   - `_get_installed_libs` (no arguments; requires `MY_GIT_DIR`)
3. **Returns:**
   - Always `0`. Outputs the space-separated list of library names on stdout (trailing space removed).

### `_lib_file`
1. **Description:** Echoes the file of the library `$1`, the `code/` layout winning over the root one: `$MY_GIT_DIR/$1/code/lib_$1.sh` when it exists, else `$MY_GIT_DIR/$1/lib_$1.sh`.
2. **Usage:**
   - `_lib_file "shell"` -> `/root/git/shell/code/lib_shell.sh`
   - `$1` — library name
3. **Returns:**
   - `0` — the path echoed on stdout, the root one when neither file exists
   - `10` (`ERROR_ARGV`) — `$1` empty (`LIB EMPTY`)

### `_lib_bats_file`
1. **Description:** Echoes the BATS suite of the library `$1`, the `code/` layout winning over the root one: `$MY_GIT_DIR/$1/code/bats/tests.bats` when it exists, else `$MY_GIT_DIR/$1/bats/tests.bats`.
2. **Usage:**
   - `_lib_bats_file "shell"` -> `/root/git/shell/code/bats/tests.bats`
   - `$1` — library name
3. **Returns:**
   - `0` — the path echoed on stdout, the root one when neither file exists
   - `10` (`ERROR_ARGV`) — `$1` empty (`LIB EMPTY`)

---

## Time Management

### `_date`
1. **Description:** Prints the current local date/time formatted as `YYYY-MM-DD HH:MM:SS`.
2. **Usage:**
   - `_date` (no arguments)
3. **Returns:**
   - Always `0`. Outputs the date string on stdout.

### `_iso_date`
1. **Description:** Prints the current UTC date/time in ISO 8601 format with milliseconds (`YYYY-MM-DDTHH:MM:SS.mmmZ`).
2. **Usage:**
   - `_iso_date` (no arguments)
3. **Returns:**
   - Always `0`. Outputs the ISO date string on stdout.

### `_timediff`
1. **Description:** Computes the duration between two timestamps in `seconds.nanoseconds` format and prints it as `<seconds>s<nanoseconds>` with full nanosecond precision (no rounding), e.g. `12s345678901`.
2. **Usage:**
   - `_timediff "start" "end"`
     - `$1` — start timestamp, e.g. `1712345678.123456789`
     - `$2` — end timestamp, same format
3. **Returns:**
   - `0` — success; outputs the duration on stdout
   - `1` — start or end time empty, or either timestamp not in `seconds.nanoseconds` format (`invalid timestamp, expected seconds.nanoseconds`)

### `_epoch_2_date`
1. **Description:** Converts an epoch timestamp (milliseconds) to a UTC date string `YYYY-MM-DD HH:MM:SS`. The input must be a non-empty numeric string of at least 4 digits (e.g. `1000` → `1970-01-01 00:00:01`).
2. **Usage:**
   - `_epoch_2_date "1712345678123"` (epoch in milliseconds)
3. **Returns:**
   - `0` — success; outputs the UTC date on stdout
   - `1` — argument empty (`DATE EMPTY`), non-numeric input (`epoch not numeric`), or input shorter than 4 digits (`epoch too short`)

### `_date_2_epoch`
1. **Description:** Converts a date string to a UTC epoch timestamp in **milliseconds** (`%s%3N`).
2. **Usage:**
   - `_date_2_epoch "2024-04-05 12:34:56"`
3. **Returns:**
   - `0` — success; outputs the epoch milliseconds on stdout
   - `1` — argument empty

---

## Array Management

> Arrays are passed by **name** (nameref), not by value. They must exist in the caller's scope.

### `_array_print`
1. **Description:** Prints all elements of an array, one per line, prefixed with their index (`[0]:value`).
2. **Usage:**
   - `_array_print "my_array"` — `$1` is the array name
3. **Returns:**
   - `0` — success
   - `1` — array name empty

### `_array_print_index`
1. **Description:** Prints the element of an array at a given index.
2. **Usage:**
   - `_array_print_index "my_array" "2"` — `$1` array name, `$2` index
3. **Returns:**
   - `0` — success; outputs the element on stdout
   - `1` — array name or index empty

### `_array_add`
1. **Description:** Appends an element to an array.
2. **Usage:**
   - `_array_add "my_array" "new_element"` — `$1` array name, `$2` element
3. **Returns:**
   - `0` — success
   - `1` — array name or element empty

### `_array_remove_last`
1. **Description:** Removes the last element of an array.
2. **Usage:**
   - `_array_remove_last "my_array"` — `$1` array name
3. **Returns:**
   - `0` — success
   - `1` — array name empty

### `_array_remove_index`
1. **Description:** Removes the element at a given index and re-indexes the array (holes are compacted).
2. **Usage:**
   - `_array_remove_index "my_array" "2"` — `$1` array name, `$2` index
3. **Returns:**
   - `0` — success
   - `1` — array name or index empty

### `_array_count_elt`
1. **Description:** Prints the number of elements in an array.
2. **Usage:**
   - `_array_count_elt "my_array"` — `$1` array name
3. **Returns:**
   - `0` — success; outputs the element count on stdout
   - `1` — no argument given

---

## YAML & JSON Management

> JSON helpers require `jq`; YAML helpers require `yq` (version 4). Unless stated otherwise, input is the JSON/YAML text (argument or stdin) and the converted output is printed on stdout.

### `_json_2_yaml`
1. **Description:** Converts JSON input to YAML using `yq`.
2. **Usage:**
   - `_json_2_yaml "$json"`
   - `echo "$json" | _json_2_yaml`
3. **Returns:**
   - `0` — success; outputs YAML on stdout
   - `10` (`ERROR_ARGV`) — `yq` not installed
   - `1` — unsupported `yq` version (needs v4) or `yq` conversion error

### `_yaml_2_json`
1. **Description:** Converts YAML input to JSON using `yq`.
2. **Usage:**
   - `_yaml_2_json "$yaml"`
   - `echo "$yaml" | _yaml_2_json`
3. **Returns:**
   - `0` — success; outputs JSON on stdout
   - `10` (`ERROR_ARGV`) — `yq` not installed
   - `1` — unsupported `yq` version (needs v4) or `yq` conversion error

### `_json_add_key_with_value`
1. **Description:** Adds a key/value pair into a JSON document at a given path. The value is inserted as a raw JSON literal (object, array, number, boolean, or quoted string), so `$4` must be valid JSON.
2. **Usage:**
   - `_json_add_key_with_value "$json" "path" "key" "value"`
     - `$1` — JSON input
     - `$2` — target path, e.g. `foo` or empty for root (keys are never prefixed with a leading dot)
     - `$3` — key to add
     - `$4` — value to set as a JSON literal, e.g. `{"a":1}`, `true`, `1`, or `"text"`
3. **Returns:**
   - `0` — success; outputs the modified JSON on stdout
   - `10` (`ERROR_ARGV`) — missing JSON/key/value, or `jq` not installed
   - `1` — `jq` processing error

### `_json_add_value_in_array`
1. **Description:** Appends a value to an array inside a JSON document (creates the array path if needed).
2. **Usage:**
   - `_json_add_value_in_array "$json" "path" "array" "value"`
     - `$1` — JSON input
     - `$2` — optional parent path prefix (if empty, `$3` is used directly); keys are never prefixed with a leading dot
     - `$3` — array key/path
     - `$4` — value to append (string, or `{...}` JSON object)
3. **Returns:**
   - `0` — success; outputs the modified JSON on stdout
   - `10` (`ERROR_ARGV`) — missing JSON/array/value, or `jq` not installed
   - `1` — `jq` processing error

### `_json_remove_key`
1. **Description:** Removes a key (or path) from a JSON document.
2. **Usage:**
   - `_json_remove_key "$json" "foo.bar"`
     - `$1` — JSON input
     - `$2` — key/path to delete, e.g. `foo` (never prefixed with a leading dot)
3. **Returns:**
   - `0` — success; outputs the modified JSON on stdout
   - `10` (`ERROR_ARGV`) — missing JSON/key, or `jq` not installed
   - `1` — `jq` processing error

### `_json_replace_key_with_value`
1. **Description:** Replaces the value of an existing key in a JSON document.
2. **Usage:**
   - `_json_replace_key_with_value "$json" "foo" "new_value"`
     - `$1` — JSON input
     - `$2` — key/path whose value to replace (never prefixed with a leading dot)
     - `$3` — new value (string)
3. **Returns:**
   - `0` — success; outputs the modified JSON on stdout
   - `10` (`ERROR_ARGV`) — missing JSON/key/value, or `jq` not installed
   - `1` — `jq` processing error

### `_json_get_value_from_key`
1. **Description:** Extracts the value of a key (or path) from a JSON document and prints it without quotes (`jq -r`). The key is resolved via `getpath`, so keys containing special characters are supported.
2. **Usage:**
   - `_json_get_value_from_key "$json" "foo.bar"`
     - `$1` — JSON input
     - `$2` — key/path to read (never prefixed with a leading dot)
3. **Returns:**
   - `0` — key found and value not `null`; outputs the raw value on stdout (a JSON string equal to `"null"` is a valid value and returns `0`)
   - `10` (`ERROR_ARGV`) — missing JSON/key, or `jq` not installed
   - `1` — key resolves to JSON `null`/missing

### `_json_get_value_from_array`
1. **Description:** Iterates the elements of an array at a given path and prints the value of a key for every matching element, one per line (`jq -r`). An optional `(match-key, match-value)` pair restricts the iteration to elements where `.[match-key] == match-value`; pass both empty to match all elements. The array path is resolved via `getpath`, so keys containing special characters are supported.
2. **Usage:**
   - `_json_get_value_from_array "$json" "content.sections" "dashboardId" "child-123" "name"` — prints the `name` of every section whose `dashboardId` equals `child-123`.
   - `_json_get_value_from_array "$json" "content.sections" "" "" "name"` — prints the `name` of every section.
     - `$1` — JSON input
     - `$2` — array path to read (never prefixed with a leading dot)
     - `$3` — match key (empty to match all)
     - `$4` — match value (empty to match all)
     - `$5` — key whose value is printed for each matching element
3. **Returns:**
   - `0` — success; outputs the key values on stdout (no output when the array is empty or no element matches)
   - `10` (`ERROR_ARGV`) — missing JSON/array path/return key, or `jq` not installed
   - `1` — `jq` processing error

---

## String Management

### `_upper`
1. **Description:** Converts the input string to uppercase.
2. **Usage:**
   - `_upper "hello world"`
   - `echo "hello world" | _upper`
3. **Returns:**
   - Always `0`. Outputs the uppercased string on stdout.

### `_lower`
1. **Description:** Converts the input string to lowercase.
2. **Usage:**
   - `_lower "HELLO WORLD"`
   - `echo "HELLO WORLD" | _lower`
3. **Returns:**
   - Always `0`. Outputs the lowercased string on stdout.

### `_remove_french`
1. **Description:** Removes all French accentuation from the input string, replacing each accented letter with its unaccented base letter (`è`/`È` → `e`/`E`, `à`/`À` → `a`/`A`, `ç`/`Ç` → `c`/`C`, ...). Covers `à â ä é è ê ë î ï ô ö ù û ü ÿ ç` and their uppercase forms. Non-accented characters (including ligatures like `œ`/`æ`) are left unchanged.
2. **Usage:**
   - `_remove_french "Crème Brûlée"`
   - `echo "déjà vu" | _remove_french`
3. **Returns:**
   - Always `0`. Outputs the accent-free string on stdout.

### `_remove_last_car`
1. **Description:** Removes the last character of the input string.
2. **Usage:**
   - `_remove_last_car "hello"`
   - `echo "hello" | _remove_last_car`
3. **Returns:**
   - Always `0`. Outputs the truncated string on stdout.

### `_is_ascii`
1. **Description:** Checks whether the given string contains only printable ASCII characters (0x20–0x7E).
2. **Usage:**
   - `_is_ascii "some-string"`
3. **Returns:**
   - `0` — string is printable ASCII
   - `1` — string contains non-ASCII or non-printable characters

### `_is_numeric`
1. **Description:** Checks whether the given string contains only digits (0–9).
2. **Usage:**
   - `_is_numeric "123"`
3. **Returns:**
   - `0` — string is numeric
   - `1` — string is empty or contains non-digit characters

### `_startswith`
1. **Description:** Checks whether a string starts with a given prefix. Pure-bash implementation (no subprocess), so it works regardless of the current `IFS` setting.
2. **Usage:**
   - `_startswith "hello world" "hello"`
     - `$1` — string to test
     - `$2` — prefix to look for
3. **Returns:**
   - `0` — string starts with the prefix
   - `1` — otherwise (or prefix not found)

### `_contains`
1. **Description:** Checks whether the first string contains a substring or regex pattern given as `$2` (tested with `[[ $1 =~ $2 ]]`).
2. **Usage:**
   - `_contains "hello world" "world"`
   - `$1` — string to search in
   - `$2` — substring or extended regular expression to look for
3. **Returns:**
   - `0` — match found
   - `1` — no match (or `$2` empty)

---

## GIT

### `_git_upstream`
1. **Description:** Echoes the upstream branch ref (e.g. `origin/main`) of the current branch in a git directory.
2. **Usage:**
   - `_git_upstream "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success; outputs the upstream ref on stdout
   - `1` — no upstream configured for the branch, or not a git repository
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_remote_url`
1. **Description:** Echoes the URL of a remote of a git directory (e.g. `https://github.com/cretinon/mcp.git`), so a caller can tell which host and which `owner/name` a project points at.
2. **Usage:**
   - `_git_remote_url "/path/to/git/repo" "origin"` — the URL origin points at
   - `$1` — directory of the git repository
   - `$2` — name of the remote (e.g. `origin`)
3. **Returns:**
   - `0` — the URL echoed on stdout.
   - `1` — no such remote in that directory, or `DIR` is not a git directory.
   - `10` (`ERROR_ARGV`) — `DIR` or `REMOTE` empty, or `git` not installed.

### `_git_token_check`
1. **Description:** The argument is never logged (`_func_start ""`), and the function itself stays silent on failure: the caller logs the reason it refuses.
2. **Usage:**
   - `_git_token_check "$AI_GITHUB_TOKEN" && echo usable`
   - `$1` — the token to validate
3. **Returns:**
   - `0` — the token is usable.
   - `10` (`ERROR_ARGV`) — the token is empty, or holds a character a GitHub token never carries.

### `_git_fetch`
1. **Description:** The fetch never prompts (`GIT_TERMINAL_PROMPT=0`, so an unusable credential fails at once instead of waiting on a terminal) and is bounded by TIMEOUT seconds.
2. **Usage:**
   - `_git_fetch "/path/to/git/repo"`
   - `_git_fetch "/path/to/git/repo" "$AI_GITHUB_TOKEN" 5` — private GitHub repository, bounded to 5 seconds
   - `$1` — directory of the git repository
   - `$2` — optional GitHub token (empty = the fetch runs unauthenticated, for a local, SSH or public remote)
   - `$3` — optional timeout in seconds (default `5`)
3. **Returns:**
   - `0` — the upstream was fetched
   - `1` — no upstream configured for the branch, or the fetch failed (unreachable remote, refused credentials, not a git repository)
   - `2` — the fetch was killed after TIMEOUT seconds
   - `10` (`ERROR_ARGV`) — `DIR` empty, `TOKEN` not shaped like a GitHub token, `TIMEOUT` not a positive integer, or `git`/`base64` not installed

### `_git_clone`
1. **Description:** The clone never prompts (`GIT_TERMINAL_PROMPT=0`, so a refused credential fails at once instead of waiting on a terminal) and is bounded by TIMEOUT seconds. Nothing is logged, so the password never reaches the journal.
2. **Usage:**
   - `_git_clone "https://github.com/cretinon/mcp.git" "" "" "/tmp/ECA/mcp"` — public repository
   - `_git_clone "https://github.com/cretinon/private.git" "$GITHUB_USERNAME" "$GITHUB_PASSWORD" "/tmp/ECA/private" 300` — private repository, bounded to 300 seconds
   - `$1` — URL of the repository (HTTPS, SSH or local path)
   - `$2` — optional user of the GitHub HTTPS basic authentication (empty with `$3` = unauthenticated)
   - `$3` — optional password of the GitHub HTTPS basic authentication
   - `$4` — destination directory, which must not exist or be empty
   - `$5` — optional timeout in seconds (default `120`)
3. **Returns:**
   - `0` — the repository was cloned
   - `1` — the clone failed (unreachable repository, refused credentials, destination not a directory) or the destination is not empty
   - `2` — the clone was killed after TIMEOUT seconds
   - `10` (`ERROR_ARGV`) — `REPO`/`DEST` empty, only one of `USER`/`PASSWORD` given, a credential holding a colon or a control character, `TIMEOUT` not a positive integer, or `git`/`base64` not installed

### `_git_pull`
1. **Description:** The work tree must be clean and the pull never prompts (`GIT_TERMINAL_PROMPT=0`) nor merges: a divergent history fails instead of creating a merge commit. The pull is bounded by TIMEOUT seconds, and nothing is logged, so the password never reaches the journal.
2. **Usage:**
   - `_git_pull "mcp" "" "" "/tmp/ECA/mcp"` — public repository
   - `_git_pull "private" "$GITHUB_USERNAME" "$GITHUB_PASSWORD" "/tmp/ECA/private" 300` — private repository, bounded to 300 seconds
   - `$1` — name the URL of the upstream remote must carry
   - `$2` — optional user of the GitHub HTTPS basic authentication (empty with `$3` = unauthenticated)
   - `$3` — optional password of the GitHub HTTPS basic authentication
   - `$4` — directory of the git work tree
   - `$5` — optional timeout in seconds (default `120`)
3. **Returns:**
   - `0` — the branch was fast-forwarded
   - `1` — `DIR` is not a git work tree, holds uncommitted changes, its upstream or the URL of its remote cannot be read, its upstream URL lacks `REPO`, or the pull failed (divergent history, refused credentials, unreachable remote)
   - `2` — the pull was killed after TIMEOUT seconds
   - `10` (`ERROR_ARGV`) — `REPO`/`DIR` empty, `REPO` holding a character outside letters, digits, dot, slash, underscore and dash, only one of `USER`/`PASSWORD` given, a credential holding a colon or a control character, `TIMEOUT` not a positive integer, or `git`/`base64` not installed

### `_git_commits_ahead`
1. **Description:** Echoes the number of commits the current branch is ahead of its upstream (`@{u}`..HEAD) in a git directory.
2. **Usage:**
   - `_git_commits_ahead "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success; outputs the commit count on stdout
   - `1` — no upstream configured for the branch, or not a git repository
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_commits_behind`
1. **Description:** Echoes the number of commits the upstream of the current branch (`@{u}`) holds and this branch does not (`HEAD..@{u}`) in a git directory. Only as fresh as the last fetch : `_git_fetch` is what makes the answer describe the remote itself.
2. **Usage:**
   - `_git_commits_behind "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success; outputs the commit count on stdout
   - `1` — no upstream configured for the branch, or not a git repository
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_staged_shortstat`
1. **Description:** Echoes the shortstat summary of the staged diff (e.g. `2 files changed, 5 insertions(+), 1 deletion(-)`) in a git directory; empty when nothing is staged.
2. **Usage:**
   - `_git_staged_shortstat "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success; outputs the shortstat on stdout (possibly empty)
   - `1` — not a git repository
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_staged_stat`
1. **Description:** Echoes the full stat block of the staged diff in a git directory; empty when nothing is staged.
2. **Usage:**
   - `_git_staged_stat "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success; outputs the stat block on stdout (possibly empty)
   - `1` — not a git repository
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_is_work_tree`
1. **Description:** Predicate that returns success when the given directory is inside a git work tree. Echoes nothing.
2. **Usage:**
   - `_git_is_work_tree "/path/to/git/repo"`
   - `$1` — directory to test
3. **Returns:**
   - `0` — the directory is inside a git work tree
   - `1` — not a git work tree (or not a git repository)
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_porcelain_status`
1. **Description:** Echoes the porcelain status (`git status --porcelain`) of a git work tree; empty when the tree is clean.
2. **Usage:**
   - `_git_porcelain_status "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success; outputs the porcelain status on stdout (possibly empty)
   - `1` — not a git work tree
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_diff`
1. **Description:** Echoes the raw git diff of a work tree. With `$2` set to `HEAD` it diffs the working tree against `HEAD`; with `--cached` it diffs the staged changes; with no `$2` it runs plain `git diff`.
2. **Usage:**
   - `_git_diff "/path/to/git/repo" "HEAD"`
   - `_git_diff "/path/to/git/repo" "--cached"`
   - `_git_diff "/path/to/git/repo"`
   - `$1` — directory of the git repository
   - `$2` — optional diff reference: `HEAD`, `--cached`, or empty for plain diff
3. **Returns:**
   - `0` — success; outputs the raw diff on stdout (possibly empty)
   - `1` — not a git work tree
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_add`
1. **Description:** Stages all changes in a git work tree (`git add -A`). Echoes nothing.
2. **Usage:**
   - `_git_add "/path/to/git/repo"`
   - `$1` — directory of the git repository
3. **Returns:**
   - `0` — success (all changes staged)
   - `1` — `git add` failed in the directory
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_commit`
1. **Description:** Commits the staged changes in a git work tree with the given message (`git commit -m`). Echoes the commit output (combined stdout+stderr).
2. **Usage:**
   - `_git_commit "/path/to/git/repo" "commit message"`
   - `$1` — directory of the git repository
   - `$2` — commit message
3. **Returns:**
   - `0` — success; outputs the commit output on stdout
   - `1` — `git commit` failed in the directory
   - `10` (`ERROR_ARGV`) — argument empty (`DIR EMPTY` / `MESSAGE EMPTY`), or `git` not installed (`GIT: not found`)

### `_git_issue_headers`
1. **Description:** Echoes the headers of a GitHub REST call in the single CRLF-separated argument `_curl` expects : the bearer TOKEN, the JSON media type and the pinned API version.
2. **Usage:**
   - `_git_issue_headers "$AI_GITHUB_TOKEN"`
   - `$1` — the GitHub token authenticating the call
3. **Returns:**
   - `0` — the headers echoed on stdout.
   - `10` (`ERROR_ARGV`) — `TOKEN` empty or not shaped like a GitHub token

### `_git_issue_create`
1. **Description:** Echoes the number, the title and the URL of the created issue, followed by the `Source:` line of the request.
2. **Usage:**
   - `_git_issue_create "cretinon/mcp" "Fix the parser" "steps to reproduce" "$AI_GITHUB_TOKEN"`
   - `$1` — repository, `owner/name`
   - `$2` — issue title (required)
   - `$3` — optional issue body, in GitHub markdown
   - `$4` — GitHub token authenticating the call
3. **Returns:**
   - `0` — the created issue echoed on stdout
   - `1` — the request failed, or the answer could not be read
   - `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `TITLE` empty, `TOKEN` unusable, or `jq` not installed

### `_git_issue_list`
1. **Description:** Echoes one line per issue -- number, state, title and comment count -- followed by its URL, newest first, and an explicit line when the repository carries none.
2. **Usage:**
   - `_git_issue_list "cretinon/mcp" "" "" "$AI_GITHUB_TOKEN"`
   - `_git_issue_list "cretinon/mcp" "all" "5" "$AI_GITHUB_TOKEN"`
   - `$1` — repository, `owner/name`
   - `$2` — optional state: `open` (default), `closed` or `all`
   - `$3` — optional number of issues returned, newest first (default `20`, capped at 100)
   - `$4` — GitHub token authenticating the call
3. **Returns:**
   - `0` — the matching issues echoed on stdout (an explicit line when there is none)
   - `1` — the request failed, or the answer could not be read
   - `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, unsupported `STATE`, `LIMIT` not a positive integer, `TOKEN` unusable, or `jq` not installed

### `_git_issue_read`
1. **Description:** Echoes a markdown block -- the header of the issue, its description, then one section per comment -- and the `Source:` line of each request; a pull request served by the same endpoint is annotated `[pull request]`.
2. **Usage:**
   - `_git_issue_read "cretinon/mcp" "7" "$AI_GITHUB_TOKEN"`
   - `$1` — repository, `owner/name`
   - `$2` — number of the issue to read
   - `$3` — GitHub token authenticating the call
3. **Returns:**
   - `0` — the issue and its comments echoed on stdout
   - `1` — a request failed, or an answer could not be read
   - `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `NUMBER` not a positive integer, `TOKEN` unusable, or `jq` not installed

### `_git_issue_close`
1. **Description:** Echoes the number, the title and the state of the closed issue, followed by the `Source:` line of the request.
2. **Usage:**
   - `_git_issue_close "cretinon/mcp" "12" "$AI_GITHUB_TOKEN"`
   - `$1` — repository, `owner/name`
   - `$2` — number of the issue to close
   - `$3` — GitHub token authenticating the call
3. **Returns:**
   - `0` — the closed issue echoed on stdout
   - `1` — the request failed, or the answer could not be read
   - `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `NUMBER` not a positive integer, `TOKEN` unusable, or `jq` not installed

### `_git_issue_count`
1. **Description:** The loop stops after ten pages, and a count that reached it is echoed with a trailing `+` (`1000+`), so a very large repository is bounded instead of uncounted.
2. **Usage:**
   - `_git_issue_count "cretinon/mcp" "$AI_GITHUB_TOKEN"` — how many open issues the repository carries
   - `$1` — repository, `owner/name`
   - `$2` — GitHub token authenticating the call
3. **Returns:**
   - `0` — the number of open issues echoed on stdout, with a `+` when the page bound stopped the count.
   - `1` — a request failed, or an answer could not be read.
   - `10` (`ERROR_ARGV`) — `REPO` empty or not `owner/name`, `TOKEN` unusable, or `jq` not installed.

---

## URL & HTTP

### `_curl`
1. **Description:** Every request is bounded by `CURL_TIMEOUT` seconds (`10` when the variable is unset, `my_warp.sh` exporting that default), so a stalled server fails instead of hanging the caller.
2. **Usage:**
   - `_curl "GET" "https://api.example.com/resource"`
   - `_curl "GET" "https://api.example.com/resource" "Authorization: Bearer x"`
   - `_curl "POST" "https://api.example.com/resource" "Content-Type: application/json" "X-Custom: 1" '{"key":"value"}'`
   - `_curl "PATCH" "https://api.example.com/resource/1" "Authorization: Bearer x" "Content-Type: application/json" '{"state":"closed"}'`
     - `$1` — HTTP method: `POST`, `PUT`, `PATCH`, `DELETE`, or `GET`
     - `$2` — URL (must be ASCII)
     - `$3` — optional header
     - `$4` — optional second header; `curl` reads one header per `-H` flag, so a longer list is carried in a single argument holding the headers separated by a CRLF (`"Authorization: Bearer x"$'\r\n'"Accept: application/json"`), which `curl` sends as distinct headers
     - `$5` — optional request body (`-d`), sent only when both header slots are filled
3. **Returns:**
   - `0` — success; outputs the response body on stdout
   - `10` (`ERROR_ARGV`) — missing method/URL, non-ASCII URL, `curl` not installed, `CURL_TIMEOUT` not a positive integer, or wrong method
   - `1` — HTTP error status detected in the response: `400 Bad Request`, `401 Unauthorized`, `403 Forbidden`, `404 Not Found`, `422 Bad validation rules`, `500 Internal Server Error`, `502 Bad Gateway`, `503 Service Unavailable`, `504 Gateway Time-out`
   - `3` — curl "URL malformed" error
   - `5` — curl "could not resolve proxy" error
   - `6` — curl "could not resolve host" (DNS) error
   - `7` — curl "failed to connect to host" error
   - `23` — curl write error
   - `26` — curl read error
   - `28` — curl timed out after `CURL_TIMEOUT` seconds
   - `35` — curl SSL connect error
   - `47` — curl "too many redirects" error
   - other — any other curl error code

### `_send_otel_notification`
1. **Description:** Sends one OTLP log record to an OpenTelemetry collector (`_curl` POST on the `/v1/logs` path of its OTLP/HTTP receiver), carrying the title, the message, the severity text with its severity number and lower case `level` field, the caller's timestamp, and the `service.name`/`host.name` resource attributes. Prints nothing on success.
2. **Usage:**
   - `_send_otel_notification "http://192.168.2.202:4318" "Backup done" "3 VMs protected" "INFO" "shell" "debian-home"` — send a notification tagged `event.type=notification`, which the collector then stores in VictoriaLogs.
   - `_send_otel_notification "http://otel-receiv:4318" "Disk full" "/var at 98%" "WARN"` — map `WARN` to severity number `13`; service and host default to their placeholder values.
     - `$1` — base URL of an OTLP/HTTP collector (e.g. `http://192.168.2.202:4318`); `/v1/logs` is appended and trailing slashes are stripped
     - `$2` — notification title (`notification.title` attribute)
     - `$3` — log body/message
     - `$4` — optional `severityText`, one of the 24 standard OTLP names in upper case (`TRACE`, `DEBUG`, `INFO`, `WARN`, `ERROR`, `FATAL`, each with an optional `2`, `3` or `4` suffix, default `INFO`); it also gives the OTLP `severityNumber` and the lower case `level` field of the record, any other text being treated as `ERROR`
     - `$5` — optional `service.name` resource attribute (default `service undefined`)
     - `$6` — optional `host.name` resource attribute (default `hostname undefined`)
3. **Returns:**
   - `0` — success; nothing is printed on stdout
   - `10` (`ERROR_ARGV`) — `$1`/`$2`/`$3` empty, or one of the interpolated values contains a backslash or a newline
   - `1` — an HTTP error status was detected by `_curl`
   - other — any curl error code forwarded from `_curl`

### `_encode_url`
1. **Description:** Percent-encodes a URL/string using `jq -Rr @uri`.
2. **Usage:**
   - `_encode_url "https://example.com/a b&c"`
   - `echo "a b&c" | _encode_url`
3. **Returns:**
   - `0` — success; outputs the encoded string on stdout
   - `10` (`ERROR_ARGV`) — empty input or `jq` not installed

### `_decode_url`
1. **Description:** Percent-decodes a URL-encoded string (handles `%XX` and `+` as space). Recursive implementation.
2. **Usage:**
   - `_decode_url "a%20b%26c"`
   - `$1` (and following args) — the encoded string
3. **Returns:**
   - `0` — success; outputs the decoded string on stdout
   - `10` (`ERROR_ARGV`) — empty input

---

## Network Management

### `_valid_ipv4`
1. **Description:** Validates that the argument is a well-formed IPv4 address (no leading zeros, each octet ≤ 255).
2. **Usage:**
   - `_valid_ipv4 "192.168.1.1"`
3. **Returns:**
   - `0` — valid IPv4
   - `10` (`ERROR_ARGV`) — no argument given
   - `1` — invalid format, leading zero, or octet > 255

### `_valid_network`
1. **Description:** Validates a network in CIDR notation, e.g. `192.168.1.0/24` (valid IP + numeric mask ≤ 32).
2. **Usage:**
   - `_valid_network "192.168.1.0/24"`
3. **Returns:**
   - `0` — valid network
   - `10` (`ERROR_ARGV`) — no argument given
   - `1` — invalid IP, missing mask, non-numeric mask, or mask > 32

### `_ip2int`
1. **Description:** Converts a dotted-quad IPv4 address to its 32-bit integer representation.
2. **Usage:**
   - `_ip2int "192.168.1.1"`
3. **Returns:**
   - `0` — success; outputs the integer on stdout
   - `10` (`ERROR_ARGV`) — missing/invalid IP

### `_int2ip`
1. **Description:** Converts a 32-bit integer (0–4294967295) to a dotted-quad IPv4 address. Out-of-range, negative, or non-numeric input is rejected.
2. **Usage:**
   - `_int2ip "3232235777"`
3. **Returns:**
   - `0` — success; outputs the IP on stdout
   - `10` (`ERROR_ARGV`) — argument empty (`INT EMPTY`), non-numeric input (`int not numeric`), or integer greater than `4294967295` (`int too large`)

### `_netmask`
1. **Description:** Converts a CIDR prefix length to a netmask, e.g. `24` → `255.255.255.0`.
2. **Usage:**
   - `_netmask "24"`
3. **Returns:**
   - `0` — success; outputs the netmask on stdout
   - `10` (`ERROR_ARGV`) — missing mask, non-numeric mask (`mask not numeric`), or mask > 32

### `_broadcast`
1. **Description:** Computes the broadcast address of a network given an IP and a CIDR mask, e.g. `192.0.2.0 24` → `192.0.2.255`.
2. **Usage:**
   - `_broadcast "192.0.2.0" "24"` — `$1` IP, `$2` mask
3. **Returns:**
   - `0` — success; outputs the broadcast address on stdout
   - `10` (`ERROR_ARGV`) — missing IP/mask, invalid IP, non-numeric mask (`mask not numeric`), or mask > 32

### `_network`
1. **Description:** Computes the network address given an IP and a CIDR mask, e.g. `192.0.2.10 24` → `192.0.2.0`.
2. **Usage:**
   - `_network "192.0.2.10" "24"` — `$1` IP, `$2` mask
3. **Returns:**
   - `0` — success; outputs the network address on stdout
   - `10` (`ERROR_ARGV`) — missing IP/mask, invalid IP, non-numeric mask (`mask not numeric`), or mask > 32

---

## SSH

> A bounded SSH call, the probe of a login, and the progress report of a whole list of hosts. They know nothing of any inventory: the address and the user are given, so a feature library keeps the resolution of its own nodes.

### `_ssh_run`
1. **Description:** Runs one command over SSH -- stdin closed (`-n`), batch mode, a connect timeout of 8 seconds -- and prints only what the command wrote on stdout, so a parsed answer is never polluted by a warning; the caller that wants the message of a failure redirects `2>&1` at its own call.
2. **Usage:**
   - `_ssh_run 192.0.2.11 debian "hostname"` -- prints the hostname of the machine
3. **Returns:**
   - `0` -- the remote command succeeded; its output is printed
   - `other` -- the exit code of `ssh` or of the remote command, forwarded without a log line of its own (the caller reports it)
   - `10` (`ERROR_ARGV`) -- address, user or command empty, or `ssh` not installed

### `_ssh_probe`
1. **Description:** Tries one SSH login -- a remote `true` -- and prints the line to report when it fails, the message of `ssh` folded on one line; the log lines of the library itself are stripped from it, so `VERBOSE` and `DEBUG` do not leak into the report.
2. **Usage:**
   - `_ssh_probe 192.0.2.11 debian` -- prints nothing when the login works
3. **Returns:**
   - `0` -- the host answered
   - `other` -- the exit code of `ssh` (255 when the login itself failed); the message it gave is printed
   - `10` (`ERROR_ARGV`) -- address or user empty, or `ssh` not installed

### `_ssh_feed`
1. **Description:** Probes the SSH login of every host of a `label address` list -- the label and the address separated by any run of blanks -- and emits one progress frame per host for `_tui_gauge`. The report holds the failures as `  label -> message` lines, and only them: an empty report means every host answered. A blank line or a line without a label is ignored.
2. **Usage:**
   - `_ssh_feed "/tmp/report" debian "$(printf 'cl1n1 192.0.2.11\ncl1n2 192.0.2.12\n')" | _tui_gauge "SSH check" "Checking ..."`
3. **Returns:**
   - `0` -- the probe ran; the report says which hosts did not answer (the caller reads it, the code of the remote login is not the code of the feed)
   - `1` -- the report file cannot be written
   - `10` (`ERROR_ARGV`) -- report path, user or host list empty, or `ssh` not installed

---

## Architecture Detection

### `_os_arch`
1. **Description:** Prints the machine hardware name (`uname -m`), e.g. `x86_64`, `armv7l`.
2. **Usage:**
   - `_os_arch` (no arguments)
3. **Returns:**
   - Always `0`. Outputs the architecture on stdout.

### `_raspberry`
1. **Description:** Returns success when the current machine architecture is `armv7l` (typical Raspberry Pi), failure otherwise.
2. **Usage:**
   - `_raspberry` (no arguments)
3. **Returns:**
   - `0` — architecture is `armv7l`
   - `1` — otherwise

### `_x86_64`
1. **Description:** Returns success when the current machine architecture is `x86_64`, failure otherwise.
2. **Usage:**
   - `_x86_64` (no arguments)
3. **Returns:**
   - `0` — architecture is `x86_64`
   - `1` — otherwise

---

## Interactive Ask Helpers

> These helpers prompt the user on the terminal. When the global `DEFAULT` is `true`, they skip the prompt and return the provided default value instead. They rely on `_valid_ipv4` / `_valid_network` for input validation.

### `_ask_yes_or_no`
1. **Description:** Asks a yes/no question. With `$2` set, the prompt shows `[Y/n]` or `[y/N]` and an empty answer uses that default. When `WHIPTAIL=true`, the question is displayed with `whiptail` instead of a text prompt. Prints `y` or `n`.
2. **Usage:**
   - `_ask_yes_or_no "Do you agree?"`
   - `_ask_yes_or_no "Do you agree?" "y"` — default answer `y`
   - `$1` — question text
   - `$2` — optional default (`y` or `n`)
3. **Returns:**
   - `0` — answered (or default used); outputs `y`/`n` on stdout
   - `10` (`ERROR_ARGV`) — question empty, invalid default, or `whiptail` not installed
   - loops with a warning until a valid `Y`/`N` (or accepted default) is entered

### `_ask_string`
1. **Description:** Asks a free-text question and prints the answer. An empty answer falls back to the optional default `$2`.
2. **Usage:**
   - `_ask_string "Project name?"`
   - `_ask_string "Project name?" "myproject"` — default `myproject`
   - `$1` — question text
   - `$2` — optional default value
3. **Returns:**
   - `0` — answered (or default used); outputs the string on stdout
   - `10` (`ERROR_ARGV`) — question empty, or default empty while `DEFAULT=true`

### `_ask_ip`
1. **Description:** Asks for an IPv4 address and validates it with `_valid_ipv4` (loop until valid). An empty answer uses the optional default `$2`.
2. **Usage:**
   - `_ask_ip "Server IP?"`
   - `_ask_ip "Server IP?" "192.168.1.1"` — default IP
   - `$1` — question text
   - `$2` — optional default IP
3. **Returns:**
   - `0` — answered (or default used); outputs the IP on stdout
   - `1` — invalid default while `DEFAULT=true` (logs `default value is not a valid ip address`)

### `_ask_network`
1. **Description:** Asks for a network in CIDR notation and validates it with `_valid_network` (loop until valid). An empty answer uses the optional default `$2`.
2. **Usage:**
   - `_ask_network "VPN network?"`
   - `_ask_network "VPN network?" "192.168.1.0/24"` — default network
   - `$1` — question text
   - `$2` — optional default network
3. **Returns:**
   - `0` — answered (or default used); outputs the network on stdout
   - `1` — invalid default while `DEFAULT=true` (logs `default value is not a valid network`)

---

## TUI Helpers

> These helpers draw a small whiptail interface. When `whiptail` is not installed, or when stdout is not a terminal (a pipe, a cron job, a test), they log the same title, text and progress messages with `_info` instead, so the caller never has to know which mode ran.

### `_tui_whiptail`
1. **Description:** Runs `whiptail` with `TERM` set to `TUI_TERM` (`ansi` by default) for that process only, a terminal type without alternate screen so the screen is not blanked between two dialogs. The dialog is drawn on stderr and the answer whiptail gives is printed on stdout.
2. **Usage:**
   - `_tui_whiptail --title "Info" --msgbox "Done" 12 78` — shows the box, prints nothing
   - `__choice=$(_tui_whiptail --title "Main" --menu "Choose:" 15 60 2 "A" "Network" "B" "Disk")` — prints the chosen tag
3. **Returns:**
   - `0` — whiptail succeeded; its answer, if any, is printed on stdout
   - `other` — the exit code of `whiptail` (`1` for No/Cancel, `255` for ESC)
   - `10` (`ERROR_ARGV`) — no argument, `TUI_TERM` not a terminal name, or `whiptail` not installed

### `_tui_can_display`
1. **Description:** Tells whether the whiptail interface can be drawn: the binary is installed and stdout is a terminal, which a pipe (a test, a CI run) is not.
2. **Usage:**
   - `if _tui_can_display ; then ... ; fi` — draws the dialogs, or prints the messages as text
3. **Returns:**
   - `0` — whiptail is installed and stdout is a terminal
   - `1` — whiptail is missing, or stdout is not a terminal

### `_tui_textbox`
1. **Description:** Shows the content of a file in a whiptail textbox `$3` lines high (20 by default), or logs its title and every line of the file with `_info` when the TUI cannot be drawn.
2. **Usage:**
   - `_tui_textbox "Missing prerequisite" "/tmp/report"`
   - `_tui_textbox "Playbook failed" "/tmp/detail" 22` -- a taller box, to show a long block at once
3. **Returns:**
   - `0` — the text was shown
   - `10` (`ERROR_ARGV`) — title empty, file inexistent, or height not a number of at least 10

### `_tui_message`
1. **Description:** Shows a whiptail message box, or logs its title and text with `_info` when the TUI cannot be drawn.
2. **Usage:**
   - `_tui_message "Prerequisites OK" "Everything is in place."`
3. **Returns:**
   - `0` — the message was shown
   - `10` (`ERROR_ARGV`) — title or text empty

### `_tui_failure_box`
1. **Description:** Shows what a failed command was, how to run it again and where its whole output was kept, in a box sized to its content: the exit code with the command, then the path of the log with its line count, then the last `TUI_PLAY_TAIL` lines of that log (15 by default). The log is never shown whole, this function never removes it, and the box never opens taller than the terminal.
2. **Usage:**
   - `_tui_failure_box "Playbook failed" "cd /srv/ansible && ansible-playbook -i inv.yaml play.yaml" "/tmp/run/play.log" "2"`
3. **Returns:**
   - `0` — the box was shown (its text is logged with `_info` when the TUI cannot be drawn)
   - `1` — the detail file cannot be created
   - `10` (`ERROR_ARGV`) — title, command or log empty, log inexistent, code not a number, or `TUI_PLAY_TAIL` not a number

### `_tui_gauge`
1. **Description:** Draws a whiptail progress gauge from the frames the caller writes on stdin, each one `XXX`, the percentage, the message and `XXX`, or logs those messages as plain `_info` lines when the TUI cannot be drawn.
2. **Usage:**
   - `printf 'XXX\n50\nInstalling ...\nXXX\n' | _tui_gauge "linux_ha" "Checking the prerequisites ..."`
3. **Returns:**
   - `0` — the frames were consumed and the messages logged
   - `other` — the exit code of `whiptail` when the user cancels the gauge
   - `10` (`ERROR_ARGV`) — title or text empty

### `_tui_gauge_frames`
1. **Description:** Reads the output of an `ansible-playbook` run on stdin, keeps it in the log file, and turns every task line into a gauge frame (`XXX`, percentage, task name, `XXX`).
2. **Usage:**
   - `ansible-playbook ... | _tui_gauge_frames "/tmp/play.log" 42 | _tui_gauge "install" "Applying ..."`
3. **Returns:**
   - `0` — the output was consumed and the log written
   - `10` (`ERROR_ARGV`) — log path empty

### `_tui_gauge_playbook`
1. **Description:** Runs an `ansible-playbook` play from its directory and shows its progress in a gauge, one frame per task, the play being listed once first (`--list-tasks`) to know how many tasks the bar spans. The whole output is kept in a log file, deleted when the play succeeded and kept when it failed, where the failure box names the command to run the play again and the path of that log.
2. **Usage:**
   - `_tui_gauge_playbook "manage_apt_proxy.yaml" "$HA_ANSIBLE_DIR" "$HA_INVENTORY" -e "apt_proxy_url=http://cache:3142"`
3. **Returns:**
   - `0` — the playbook succeeded, its log removed
   - `other` — the exit code of `ansible-playbook`, forwarded after the failure box, its log kept
   - `10` (`ERROR_ARGV`) — playbook, directory or inventory empty or inexistent, or `ansible-playbook` not installed

### `_tui_ok_cancel_box`
1. **Description:** Shows the content of a file in a whiptail box whose buttons are `$3` and `$4` (`OK` and `CANCEL` by default), the box widening to its longest line within the terminal width (a line's width counted in characters, not in display columns), or logs it with `_info` when the TUI cannot be drawn, no answer being possible then.
2. **Usage:**
   - `if _tui_ok_cancel_box "Missing inventory" "/tmp/report" ; then ... ; fi`
   - `if _tui_ok_cancel_box "Replicate ?" "/tmp/report" "Yes" "No" ; then ... ; fi`
3. **Returns:**
   - `0` — the user pressed the `$3` button
   - `1` — the user pressed the `$4` button
   - `3` — the TUI cannot be drawn, so the question was not asked
   - `other` — the exit code of `whiptail` (`255` when the user presses ESC)
   - `10` (`ERROR_ARGV`) — title or button label empty, or file inexistent

### `_tui_menu`
1. **Description:** Asks one entry of a whiptail menu and prints the tag of the chosen entry, or fails when the menu is cancelled.
2. **Usage:**
   - `_tui_menu "Main" "Choose an action:" 15 60 3 "A" "Network" "B" "Disk" "C" "Exit"`
3. **Returns:**
   - `0` — the tag of the chosen entry is printed on stdout
   - `1` — the user cancelled the menu, or the TUI cannot be drawn
   - `10` (`ERROR_ARGV`) — title or prompt empty, a size that is not a number, or fewer than two entries

### `_tui_yes_no_box`
1. **Description:** Shows the content of a file in a whiptail box whose buttons are `Yes` and `No`, or logs it with `_info` when the TUI cannot be drawn.
2. **Usage:**
   - `if _tui_yes_no_box "Replicate the proxy ?" "/tmp/detail" ; then ... ; fi`
3. **Returns:**
   - `0` — the user pressed Yes
   - `1` — the user pressed No
   - `3` — the TUI cannot be drawn, so the question was not asked
   - `10` (`ERROR_ARGV`) — title empty, or file inexistent

### `_tui_can_ask`
1. **Description:** Tells whether an answer can be asked on the terminal: whiptail is installed and stderr is a terminal, an input box writing its answer on stdout so that the caller can capture it.
2. **Usage:**
   - `if _tui_can_ask ; then ... ; fi` — asks the question, or fails
3. **Returns:**
   - `0` — whiptail is installed and stderr is a terminal
   - `1` — whiptail is missing, or stderr is not a terminal

### `_tui_input_box`
1. **Description:** Asks one line in a whiptail input box (`--passwordbox` when `$4` is `true`) and prints the answer, or logs the prompt and fails when the TUI cannot be drawn.
2. **Usage:**
   - `_tui_input_box "Linux HA" "Node name ?" "" "false"` — prints what the user typed
   - `_tui_input_box "Linux HA" "hacluster password ?" "" "true"` — the answer is masked
3. **Returns:**
   - `0` — the answer is printed on stdout
   - `1` — the user cancelled, or the TUI cannot be drawn (no answer to print)
   - `10` (`ERROR_ARGV`) — title or prompt empty, or `masked` not `true`/`false`

---

## Display Helpers

### `_showU8Variation`
1. **Description:** Displays a UTF-8 table showing how characters render in the terminal using variation selectors. The first argument selects the variation selector (1–26); the remaining arguments are hex code points (e.g. `24` for the table of `0x2400`-based glyphs). When no hex code point is given, the table defaults to `26` (U+2600 Miscellaneous Symbols).
2. **Usage:**
   - `_showU8Variation 24 24`
   - `_showU8Variation 7` — selector only; defaults to code point `26`
   - `$1` — variation selector number (1–256; values 1–16 map to U+FE00–U+FE0F, 17–256 to U+E0100–U+E01EF)
   - `$@` — hex code point arguments
3. **Returns:**
   - `0` — table printed to stdout (exit status of the last `printf`)
   - `1` — `$1` empty (`VARIATION SELECTOR EMPTY`), not numeric (`VARIATION SELECTOR not numeric`), or outside 1–256 (`VARIATION SELECTOR must be between 1 and 256`)
   - Not telemetry-instrumented.

### `_show_color_code`
1. **Description:** Prints a matrix of ANSI escape codes combining background, text, and mode attributes so the user can see how every `\e[<bg>;<mode>;<color>m` combination renders. With an argument, that text is used as the sample instead of the escape sequence itself.
2. **Usage:**
   - `_show_color_code`
   - `_show_color_code "sample"` — print `sample` with each combination
3. **Returns:**
   - Always `0` (exit status of the last `printf`). Prints the color matrix to stdout. Not telemetry-instrumented.

---

## Tests & CI

> These functions are the orchestrator's testing/CI entry points. They rely on the runtime globals `$LIB`, `$MY_GIT_DIR`, `$GREP`, and `$DRY_RUN` set by `my_warp.sh`.

### `_shellcheck`
1. **Description:** Runs ShellCheck on the target library files and then applies the project's custom lint rules (each function must have exactly one `# usage:`/`# call:` line and 1–2 `# description:` lines directly above its definition; `_error` must be followed by `return`/`exit` >0; use `$GREP` not raw `grep`; `_func_end` must take an argument and be followed by `return`/`exit`; `_func_end "1"` requires an `_error` on the same line; `return 0` is only allowed immediately before a closing `}` (the end of a function/block), so a `_func_end "0" ; return 0` directly followed by the function's closing brace is fine even when the file continues with top-level code after that brace; use `_curl` not raw `curl`; no `docker` piped to another command; `$?` must be tested with an `_error`; every `return` in a function that calls `_func_start` must be on the same line as `_func_end` — stack-balance rule). Comment lines and lines exempted with `# no _shellcheck` are skipped. Prints `no error found with shellcheck in ...` on success.
2. **Usage:**
   - `_shellcheck "file1.sh" "file2.sh"` — check the given files
   - `_shellcheck` — check all `*.sh` files under `$MY_GIT_DIR/$LIB` (requires `$LIB` set and the file of the library to exist)
3. **Returns:**
   - `0` — ShellCheck and all custom lint checks pass
   - `10` (`ERROR_ARGV`) — `shellcheck` not installed
   - `1` — lib file not found, ShellCheck errors, or a custom lint rule violation

### `_bats`
1. **Description:** Runs the BATS suite of the library `$LIB` (`code/bats/tests.bats` first, then `bats/tests.bats`) with verbose output. When an optional `$1` regex filter is given, only the tests whose name matches that regex are run (forwarded verbatim to `bats --filter <regex>`): a single test can be selected with a unique substring or an anchored `^exact name$`, several tests with an alternation such as `'name1|name2'`. A filter that matches no test still exits `0` (bats semantics), so verify the pattern if nothing ran.
2. **Usage:**
   - `_bats` — run the whole suite; requires `$LIB` set and the suite of the library to exist
   - `_bats "_load_lib"` — run only the tests whose name contains `_load_lib`
   - `_bats "^_load_lib => true$"` — run exactly one test
   - `_bats "alpha one|beta two"` — run several tests
   - `$1` — optional filter regex matched against the `@test` names
3. **Returns:**
   - `0` — BATS tests passed (a no-match filter also returns `0`)
   - `10` (`ERROR_ARGV`) — `$LIB` empty, lib file not found, or more than one argument given (only one filter regex is supported)
   - `1` — `bats` not installed or tests failed

### `_kcov`
1. **Description:** Measures test code coverage of the library `$LIB` using `kcov`, prints per-file coverage percentages (from `coverage.json`), and uploads the `cobertura.xml` report to Codecov when `codecov`, `$CODECOV_TOKEN`, and `$GITHUB_USERNAME` are available. Does nothing (dry-run) when `$DRY_RUN` is `true`. When the argument `AI` is passed, the temporary report directory is **not** removed; instead the full path of `cobertura.xml` is logged with `_info`.
2. **Usage:**
   - `_kcov` — requires `$LIB` set and `kcov` installed; cleans up the temporary report
   - `_kcov AI` — same as above, but keeps the report and prints its full path via `_info`
   - `$1` — optional; when set to `AI`, keeps the `cobertura.xml` report
3. **Returns:**
   - `0` — success (dry-run included; upload return code is not checked — see TODO in source)
   - `10` (`ERROR_ARGV`) — `$LIB` empty, `kcov` not installed, or `jq` not installed
   - `1` — `_tmp_dir` failed

### `_kcov_resume`
1. **Description:** Summarizes the coverage report produced by `_kcov`: locates the `cobertura.xml` file inside the given kcov temporary/report directory and prints, for each file present in the report, the line numbers that are **not covered** (i.e. with `hits="0"`). The file list is discovered from the report itself (e.g. `lib_shell.sh` + `my_warp.sh` for the shell lib, `lib_tempo_shell.sh` for the tempo_shell lib). Output is one line per file as `file:line1,line2,...`; a file with every line covered prints `file:` followed by an empty list.
2. **Usage:**
   - `_kcov_resume "$__tmp"` — where `$__tmp` is the temporary directory used by `_kcov` (or any directory containing a `cobertura.xml`)
   - `$1` — directory containing the kcov report (`cobertura.xml`); may be the `_kcov` temp dir or the kept report dir
3. **Returns:**
   - `0` — success; outputs the uncovered line numbers per file on stdout
   - `10` (`ERROR_ARGV`) — directory argument empty or directory does not exist
   - `1` — no `cobertura.xml` found inside the directory

---

## Demo

### `_hello_world`
1. **Description:** Demo function that prints `Hello world` and exercises all logger levels (`_success`, `_verbose`, `_info`, `_warning`, `_error`).
2. **Usage:**
   - `_hello_world` (no arguments)
3. **Returns:**
   - Always `0`. Outputs `Hello world` on stdout and log lines on stderr.

---

## Global Variables Reference

| Variable | Type | Purpose |
|----------|------|---------|
| `CHECK_KO` | string (ANSI) | Red ✗ prefix used by error logs |
| `CHECK_WARN` | string (ANSI) | Yellow ▲ prefix used by warning logs |
| `CHECK_SUCCESS` | string (ANSI) | Green ✓ prefix used by success logs |
| `CHECK_INFO` | string (ANSI) | Blue ★ prefix used by info logs |
| `ERROR_ARGV` | integer | Exit code (`10`) used for argument/validation errors |
| `GREP` / `EGREP` | string | Preconfigured `grep --text` binary path |
| `VERBOSE_SPACE` | string | Function-trace indentation prefix built by `_verbose_func_space` |
| `FUNC_LIST` | array | Telemetry stack of `function:start_time` entries |
| `VERBOSE` / `DEBUG` | boolean | Enable verbose / debug logging (consumed by `_log`, `_func_start`, `_func_end`) |
| `DRY_RUN` | boolean | When `true`, `_kcov` skips the real coverage run |
| `DEFAULT` | boolean | When `true`, the `_ask_*` helpers return the provided default without prompting |
| `FORCE` | boolean | When `true`, bypasses the cache (used by `_check_cache_or_force` in the `tempo_shell` feature library) |
| `YUBIKEY` | boolean | Enables YubiKey integrations in the `tempo_shell` feature library |
| `LIB` | string | Currently selected library name (`_process_opts`, `_usage`, `_load_lib`, `_shellcheck`, `_bats`, `_kcov`) |
| `MY_GIT_DIR` | string | Base directory of the local git repositories |
| `CUR_NAME` | string | Name of the running orchestrator script (`${0##*/}`), used in help/usage output |
| `OPTS` | string | Normalized option string produced by `getopt` in `_process_opts` |
| `ACTION` | boolean | Set to `true` when `--help`, `--bats`, `--shellcheck`, `--kcov` or `--list-libs` was requested |
| `GETOPT_SHORT_<LIB>` | string | Per-library short option list consumed by `_getopt_short` (e.g. `GETOPT_SHORT_SHELL=h,v,d,b,s,k`) |
