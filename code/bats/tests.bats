#!/usr/bin/env bats

# global var (DEBUG/VERBOSE are overridable via env: DEBUG=true VERBOSE=true bats ...)
VERBOSE=${VERBOSE:-false}
DEBUG=${DEBUG:-false}
SYSLOG=${SYSLOG:-false}
DEFAULT=false
YUBIKEY=false
FUNC_LIST=()
unset LIB
CUR_NAME=${FUNCNAME[0]}

# load our shell functions and all libs
source $MY_GIT_DIR/shell/code/lib_shell.sh

CHECK_KO="[KO]"
CHECK_WARN="[WARN]"
CHECK_INFO="[INFO]"


setup() {
    load '/usr/lib/bats/bats-support/load'
    load '/usr/lib/bats/bats-assert/load'
    # no test may reach the real journal: the syslog helper is stubbed for every test
    logger() { cat >> "$BATS_TEST_TMPDIR/journal_entry"; return 0; }
}

teardown() {
    # a test that points MY_GIT_DIR at a fixture tree restores it here, even when
    # an assertion aborted it
    if [ -n "${SAVED_MY_GIT_DIR:-}" ]; then MY_GIT_DIR="$SAVED_MY_GIT_DIR"; unset SAVED_MY_GIT_DIR; fi
    # the _tmp_file/_tmp_dir tests let the library create its /tmp/<script> directory
    rm -rf "/tmp/eca_tmp_file_probe" "/tmp/eca_tmp_file_nodir" "/tmp/eca_tmp_file_notouch" \
           "/tmp/eca_tmp_dir_probe" "/tmp/eca_tmp_dir_nodir" "/tmp/-bash"
}

####################################################################################################
########################################### PROCESS OPTS ###########################################
####################################################################################################

@test "_getopt_short" {
  run _getopt_short
  [[ "$output" == *"h,v,d,b,s,k"* ]]
}

@test "_getopt_long" {
  run _getopt_long
  [[ "$output" = *"shell:"*"debug,verbose,help,list-libs,bats,shellcheck,kcov,doc,dry-run"*"lib:" ]]
}

@test "list-libs" {
  run $MY_GIT_DIR/shell/code/my_warp.sh -v --list-libs
  assert_output --partial 'shell'
}

@test "shellcheck" {
  run $MY_GIT_DIR/shell/code/my_warp.sh -v --lib shell -s
  assert_success
}

@test "_process_opts => bad first argument" {
  run $MY_GIT_DIR/shell/code/my_warp.sh hello_world
  assert_failure
  [[ "$output" == *"Bad or missing argument"* ]]
}

@test "_process_opts => --default --force --yubikey" {
  run $MY_GIT_DIR/shell/code/my_warp.sh --default --force --yubikey --lib shell hello_world
  assert_success
}

####################################################################################################
############################################## USAGES ##############################################
####################################################################################################

@test "usage" {
  run $MY_GIT_DIR/shell/code/my_warp.sh -v -h
  assert_output "Usage :
  * This help                          => my_warp.sh -h | --help
  * Verbose                            => my_warp.sh -v | --verbose
  * Debug                              => my_warp.sh -d | --debug
  * Dry run                            => my_warp.sh --dry-run
  * Select default values when asked   => my_warp.sh --default
  * Force action                       => my_warp.sh --force
  * Use a Yubikey                      => my_warp.sh --yubikey
  * List avaliable libs                => my_warp.sh --list-libs
  * Use any lib                        => my_warp.sh --lib lib_name
  * Bash Automated Testing System      => my_warp.sh -b | --bats --lib lib_name
  * Bats subset (regex filter)         => my_warp.sh -b --lib lib_name '<regex>'
  * Shell Syntax Checking              => my_warp.sh -s | --shellcheck --lib lib_name
  * Code coverage                      => my_warp.sh -k | --kcov --lib lib_name
  * Code coverage keep report (AI)     => my_warp.sh -k AI --lib lib_name"
}

@test "usage calls _usage_shell when defined" {
  _usage_shell() { echo "custom shell usage"; }
  LIB=shell
  run _usage
  assert_success
  [[ "$output" == *"custom shell usage"* ]]
}

####################################################################################################
######################################### LOAD LIBS & CONF #########################################
####################################################################################################

@test "_load_lib => true" {
  run _load_lib shell
  assert_success
}

@test "_load_lib => false" {
  run _load_lib this_lib_doesnot_exist
  assert_failure
}

@test "_load_lib => empty" {
  run _load_lib
  assert_failure
}

@test "_load_conf => true" {
  run _load_conf ${HOME}/conf/my_warp.conf
  assert_success
}

@test "_load_conf => false" {
  run _load_conf this_conf_doesnot_exist
  assert_failure
}

@test "_load_conf => empty" {
  run _load_conf
  assert_failure
}

@test "_load_conf => sources my_ variant when present" {
  local __dir="$BATS_TEST_TMPDIR/conf_my"
  mkdir -p "$__dir"
  echo "TEST_CONF_VAR=base" > "$__dir/test.conf"
  echo "TEST_CONF_VAR=my"   > "$__dir/my_test.conf"
  run _load_conf "$__dir/test.conf"
  assert_success
  rm -rf "$__dir"
}

@test "_get_installed_libs" {
  run _get_installed_libs
  [[ "$output" == *"shell"* ]]
}

@test "_get_installed_libs => lists a library of the code layout" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/fakelib/code"
  touch "$__root/fakelib/code/lib_fakelib.sh"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  run _get_installed_libs
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  assert_success
  [[ "$output" == *"fakelib"* ]]
}

@test "_lib_file => the code layout wins over the root one" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/fakelib/code"
  touch "$__root/fakelib/lib_fakelib.sh" "$__root/fakelib/code/lib_fakelib.sh"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  run _lib_file fakelib
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  assert_success
  assert_output "$__root/fakelib/code/lib_fakelib.sh"
}

@test "_lib_file => falls back to the root layout" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/fakelib"
  touch "$__root/fakelib/lib_fakelib.sh"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  run _lib_file fakelib
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  assert_success
  assert_output "$__root/fakelib/lib_fakelib.sh"
}

@test "_lib_file => empty" {
  run _lib_file
  assert_failure
}

@test "_lib_bats_file => the code layout wins over the root one" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/fakelib/code/bats" "$__root/fakelib/bats"
  touch "$__root/fakelib/bats/tests.bats" "$__root/fakelib/code/bats/tests.bats"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  run _lib_bats_file fakelib
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  assert_success
  assert_output "$__root/fakelib/code/bats/tests.bats"
}

@test "_lib_bats_file => falls back to the root layout" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/fakelib/bats"
  touch "$__root/fakelib/bats/tests.bats"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  run _lib_bats_file fakelib
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  assert_success
  assert_output "$__root/fakelib/bats/tests.bats"
}

@test "_lib_bats_file => empty" {
  run _lib_bats_file
  assert_failure
}

@test "_load_lib => sources the code layout" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/thelib/code"
  printf '%s\n' 'echo "loaded-thelib"' > "$__root/thelib/code/lib_thelib.sh"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  run _load_lib thelib
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  assert_success
  assert_output --partial 'loaded-thelib'
}

@test "_usage => lists the commands of a code layout library" {
  local __root="$BATS_TEST_TMPDIR/git"
  mkdir -p "$__root/fakelib/code"
  printf '%s\n' '# usage: fakelib_hello' 'echo "hi"' > "$__root/fakelib/code/lib_fakelib.sh"
  SAVED_MY_GIT_DIR="$MY_GIT_DIR"
  MY_GIT_DIR="$__root"
  LIB=fakelib
  run _usage
  MY_GIT_DIR="$SAVED_MY_GIT_DIR"
  unset LIB
  assert_success
  assert_output --partial '--lib fakelib hello'
}

####################################################################################################
######################################### DEBUG MANAGEMENT #########################################
####################################################################################################

@test "_verbose_func_space builds correct VERBOSE_SPACE" {
    FUNC_LIST=("func1:123" "func2:456")
    _verbose_func_space
    [[ "$VERBOSE_SPACE" == " func1 > func2 >" ]]
}

@test "_func_start/_func_end manage FUNC_LIST" {
    FUNC_LIST=()
    _func_start
    [[ "${#FUNC_LIST[@]}" -eq 1 ]]
    [[ "${FUNC_LIST[0]}" == *":"* ]]
    _func_end "0"
    [[ "${#FUNC_LIST[@]}" -eq 0 ]]
}

@test "_func_end without arg keeps FUNC_LIST balanced" {
    FUNC_LIST=()
    _func_start
    _func_end
    [[ "${#FUNC_LIST[@]}" -eq 0 ]]
}

@test "_func_start/_func_end rebuild VERBOSE_SPACE when logging off" {
    local __me="${FUNCNAME[0]}"
    VERBOSE_SPACE="STALE"
    FUNC_LIST=()
    DEBUG=false
    VERBOSE=false
    _func_start
    [ "$VERBOSE_SPACE" = " $__me >" ]
    _func_end "0"
    [ "$VERBOSE_SPACE" = " $__me >" ]
    [[ "${#FUNC_LIST[@]}" -eq 0 ]]
}

@test "_func_start debug output with args" {
    DEBUG=true
    VERBOSE=true
    FUNC_LIST=()
    run _func_start "arg1" "arg2"
    [[ "$output" == *"Start"* ]]
    [[ "$output" == *'Start > $1:"arg1"'* ]]
    [[ "$output" == *'Start > $2:"arg2"'* ]]
    FUNC_LIST=()
}

@test "_func_start debug output no args" {
    DEBUG=true
    VERBOSE=true
    FUNC_LIST=()
    run _func_start
    [[ "$output" == *"Start"* ]]
    [[ "$output" == *"no args"* ]]
    FUNC_LIST=()
}

@test "_error logs error message" {
    DEBUG=true
    run _error "Something failed"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Something failed"* ]]
}

@test "_warning logs warning message" {
    DEBUG=true
    run _warning "Be careful"
    [[ "$output" == *"Be careful"* ]]
}

@test "_debug logs debug message only when DEBUG=true" {
    DEBUG=false
    run _debug "Hidden"
    [ "$output" = "" ]

    DEBUG=true
    run _debug "Visible"
    [[ "$output" == *"Visible"* ]]
}

@test "_verbose logs message only when VERBOSE=true" {
    VERBOSE=false
    run _verbose "Hidden"
    [ "$output" = "" ]

    VERBOSE=true
    run _verbose "Shown"
    [[ "$output" == *"Shown"* ]]
}

@test "_log suppressed path leaves VERBOSE_SPACE untouched" {
    VERBOSE_SPACE="STALE"
    FUNC_LIST=("f1:100")
    DEBUG=false
    _debug "Hidden" >/dev/null 2>&1
    [ "$VERBOSE_SPACE" = "STALE" ]
}

@test "_log both-off path leaves VERBOSE_SPACE untouched" {
    VERBOSE_SPACE="STALE"
    FUNC_LIST=("f1:100")
    DEBUG=false
    VERBOSE=false
    _error "msg" >/dev/null 2>&1
    [ "$VERBOSE_SPACE" = "STALE" ]
}

@test "_log VERBOSE-only path rebuilds VERBOSE_SPACE" {
    VERBOSE_SPACE="STALE"
    FUNC_LIST=("f1:100")
    DEBUG=false
    VERBOSE=true
    _error "msg" >/dev/null 2>&1
    [ "$VERBOSE_SPACE" != "STALE" ]
    [[ "$VERBOSE_SPACE" == " f1 >" ]]
}

@test "_verbose_file dumps existing file when VERBOSE=true" {
    local __f="$BATS_TEST_TMPDIR/dump_verbose.txt"
    echo "content line" > "$__f"
    VERBOSE=true
    run _verbose_file "$__f"
    assert_success
    [[ "$output" == *"--- dump file start"* ]]
    [[ "$output" == *"content line"* ]]
    [[ "$output" == *"--- dump file end"* ]]
    rm -f "$__f"
}

@test "_verbose_file on missing file => error" {
    run _verbose_file "$BATS_TEST_TMPDIR/does_not_exist_verbose"
    assert_failure
    [[ "$output" == *"can verbose"* ]]
}

####################################################################################################
############################################ SIMPLE TEST ###########################################
####################################################################################################

@test "_func_exist => true" {
  run _func_exist "_func_exist"
  assert_success
}

@test "_func_exist => false" {
  run _func_exist "_this_func_doesnot_exist"
  assert_failure
}

@test "_start_with => true" {
  run _startswith "-toto" "-"
  assert_success
}

@test "_start_with => false" {
  run _startswith "-toto" "*"
  assert_failure
}

@test "_start_with => true with IFS empty" {
  IFS=''
  run _startswith "-toto" "-"
  assert_success
}

@test "_start_with => false with IFS empty" {
  IFS=''
  run _startswith "-toto" "*"
  assert_failure
}

@test "_contains => true" {
  run _contains "hello world" "world"
  assert_success
}

@test "_contains => false" {
  run _contains "hello world" "xyz"
  assert_failure
}

@test "_is_numeric => true" {
  run _is_numeric "123"
  assert_success
}

@test "_is_numeric => false" {
  run _is_numeric "abc"
  assert_failure
}

@test "_is_numeric => empty" {
  run _is_numeric ""
  assert_failure
}

@test "_is_numeric => unicode digits rejected" {
  run _is_numeric "١٢٣"
  assert_failure
}

@test "_exist => true" {
  local this_var_exist=1
  run _exist $this_var_exist
  assert_success
}

@test "_exist => false" {
  run _exist $this_var_doesnot_exist
  assert_failure
}

@test "_installed => true" {
  run _installed "bats"
  assert_success
}

@test "_installed => false" {
  run _installed "batse"
  assert_failure
}

@test "_fileexist => true" {
  run _fileexist "$MY_GIT_DIR/shell/code/lib_shell.sh"
  assert_success
}

@test "_fileexist => false" {
  run _fileexist "$MY_GIT_DIR/shell/code/lib_shell.sh2"
  assert_failure
}

@test "_remotefileexist => true" {
  run _remotefileexist "$MY_GIT_DIR/shell/code/lib_shell.sh"
  assert_success
}

@test "_remotefileexist => false" {
  run _remotefileexist "$MY_GIT_DIR/shell/code/lib_shell.sh2"
  assert_failure
}

@test "_remotefileexist => timeout" {
  timeout() { return 124; }
  VERBOSE=true
  run _remotefileexist "$MY_GIT_DIR/shell/code/lib_shell.sh"
  assert_failure
  [[ "$output" == *"Timeout"* ]]
}

@test "_raspberry" {
  run _raspberry
  assert_failure
}

@test "_x86_64" {
  run _x86_64
  assert_success
}

####################################################################################################
######################################## NETWORK MANAGEMENT ########################################
####################################################################################################

@test "_valid_network" {
  run echo $(_valid_network "192.168.0.0/32")
  assert_success
}

@test "_valid_network => non-numeric mask" {
  run _valid_network "192.168.1.0/abc"
  assert_failure
  [[ "$output" == *"mask not numeric"* ]]
}

@test "_valid_network => mask > 32" {
  run _valid_network "192.168.1.0/33"
  assert_failure
  [[ "$output" == *"mask > 32"* ]]
}

@test "_valid_network => missing mask" {
  run _valid_network "192.168.1.0"
  assert_failure
  [[ "$output" == *"MASK EMPTY"* ]]
}

@test "_valid_network => empty" {
  run _valid_network
  assert_failure
  [[ "$output" == *"NETWORK EMPTY"* ]]
}

@test "_ip2int" {
  run echo $(_ip2int "192.168.0.0")
  assert_output "3232235520"
}

@test "_int2ip" {
  run echo $(_int2ip "3232235520")
  assert_output "192.168.0.0"
}

@test "_int2ip => too large" {
  run _int2ip "4294967296"
  assert_failure
  [[ "$output" == *"int too large"* ]]
}

@test "_int2ip => huge int wraps nothing" {
  run _int2ip "9999999999999"
  assert_failure
  [[ "$output" == *"int too large"* ]]
}

@test "_int2ip => negative" {
  run _int2ip "-1"
  assert_failure
  [[ "$output" == *"int not numeric"* ]]
}

@test "_int2ip => non-numeric" {
  run _int2ip "abc"
  assert_failure
  [[ "$output" == *"int not numeric"* ]]
}

@test "_int2ip => empty" {
  run _int2ip ""
  assert_failure
  [[ "$output" == *"INT EMPTY"* ]]
}

@test "_netmask" {
  run echo $(_netmask "24")
  assert_output "255.255.255.0"
}

@test "_netmask => non-numeric mask" {
  run _netmask "abc"
  assert_failure
  [[ "$output" == *"mask not numeric"* ]]
}

@test "_broadcast" {
  run echo $(_broadcast "192.168.2.0" "24")
  assert_output "192.168.2.255"
}

@test "_broadcast => non-numeric mask" {
  run _broadcast "192.168.2.0" "abc"
  assert_failure
  [[ "$output" == *"mask not numeric"* ]]
}

@test "_network" {
  run echo $(_network "192.168.2.0" "24")
  assert_output "192.168.2.0"
}

@test "_network => non-numeric mask" {
  run _network "192.168.2.0" "abc"
  assert_failure
  [[ "$output" == *"mask not numeric"* ]]
}

####################################################################################################
######################################## STRING MANAGEMENT #########################################
####################################################################################################

@test "_upper" {
  run _upper "azerty*é"
  assert_output "AZERTY*é"
}

@test "| _upper" {
  run echo $(echo "azerty*é" | _upper)
  assert_output "AZERTY*é"
}

@test "_lower" {
  run _lower "AZERTY*é"
  assert_output "azerty*é"
}

@test "| _lower" {
  run echo $(echo "AZERTY*é" | _lower)
  assert_output "azerty*é"
}

@test "_upper => empty input" {
  run _upper ""
  assert_output ""
}

@test "_lower => empty input" {
  run _lower ""
  assert_output ""
}

@test "_remove_french" {
  run _remove_french "àâäéèêëîïôöùûüÿçÀÂÄÉÈÊËÎÏÔÖÙÛÜŸÇ"
  assert_output "aaaeeeeiioouuuycAAAEEEEIIOOUUUYC"
}

@test "| _remove_french" {
  run echo $(echo "Héllo Wörld Crème Brûlée Noël à Nîmes déjà vu" | _remove_french)
  assert_output "Hello World Creme Brulee Noel a Nimes deja vu"
}

@test "_remove_french => empty input" {
  run _remove_french ""
  assert_output ""
}

@test "_remove_french => no accent leaves string unchanged" {
  run _remove_french "azerty 123 ABC"
  assert_output "azerty 123 ABC"
}

@test "_remove_french => chained with _upper" {
  run echo $(echo "déjà vu" | _remove_french | _upper)
  assert_output "DEJA VU"
}

@test "_remove_last_car" {
  run _remove_last_car "hello"
  assert_output "hell"
}

@test "| _remove_last_car" {
  run echo $(echo "hello" | _remove_last_car)
  assert_output "hell"
}

@test "_remove_last_car => empty input" {
  run _remove_last_car ""
  assert_output ""
}

@test "_is_ascii => true" {
  run _is_ascii "some-string_123"
  assert_success
}

@test "_is_ascii => empty" {
  run _is_ascii ""
  assert_success
}

@test "_is_ascii => non-ASCII" {
  run _is_ascii "café"
  assert_failure
}

@test "_is_ascii => tab" {
  run _is_ascii $'a\tb'
  assert_failure
}

@test "_showU8Variation" {
  run _showU8Variation 24 24
  assert_success
}

@test "_showU8Variation zero codepoint" {
  run _showU8Variation 24 0
  assert_success
}

@test "_showU8Variation defaults codepoint to 26" {
  run _showU8Variation 7
  assert_success
  [[ "$output" == *"U026yx"* ]]
  [[ "$output" == *"defaulting to 26"* ]]
}

@test "_showU8Variation => empty selector" {
  run _showU8Variation
  assert_failure
  [[ "$output" == *"VARIATION SELECTOR EMPTY"* ]]
}

@test "_showU8Variation => non-numeric selector" {
  run _showU8Variation "abc" 24
  assert_failure
  [[ "$output" == *"VARIATION SELECTOR not numeric"* ]]
}

@test "_showU8Variation => selector out of range" {
  run _showU8Variation 257 24
  assert_failure
  [[ "$output" == *"must be between 1 and 256"* ]]
}

@test "_show_color_code" {
  run _show_color_code
  assert_success
}

@test "_show_color_code with text arg" {
  run _show_color_code "sample"
  assert_success
}

####################################################################################################
########################################### YAML & JSON ############################################
####################################################################################################

@test "_json_2_yaml" {
  IFS=''
  run echo $(echo "{ \"networks\": { \"internet_access\": { \"external\": [true,false], \"name\": \"internet_access\" }, \"vpn_access\": { \"external\": true, \"name\": \"vpn_access\" } } }" | _json_2_yaml)
  assert_output "networks:
  internet_access:
    external:
      - true
      - false
    name: internet_access
  vpn_access:
    external: true
    name: vpn_access"
}

@test "_yaml_2_json" {
  run echo $(echo "networks:
  internet_access:
    external:
      - true
      - false
    name: internet_access
  vpn_access:
    external: true
    name: vpn_access" | _yaml_2_json)
    assert_output "{ \"networks\": { \"internet_access\": { \"external\": [ true, false ], \"name\": \"internet_access\" }, \"vpn_access\": { \"external\": true, \"name\": \"vpn_access\" } } }"
}

@test "_yaml_2_json => unsupported yq version" {
  yq() { echo "yq (https://github.com/mikefarah/yq/) version v3.0.0"; }
  run _yaml_2_json "{}"
  assert_failure
  [[ "$output" == *"not supported"* ]]
}

@test "_yaml_2_json => unparseable yq version" {
  yq() { echo "unexpected-format"; }
  run _yaml_2_json "{}"
  assert_failure
  [[ "$output" == *"not supported"* ]]
}

@test "_json_add_key_with_value => boolean" {
  IFS=''
  run echo $(_json_add_key_with_value "{}" "" "toto" "true")
  assert_output "{
  \"toto\": true
}"
}

@test "_json_add_key_with_value => int" {
  IFS=''
  run echo $(_json_add_key_with_value "{}" "" "toto" "1")
  assert_output "{
  \"toto\": 1
}"
}

@test "_json_add_key_with_value => text" {
  IFS=''
  run echo $(_json_add_key_with_value "{}" "" "toto" "\"text\"")
  assert_output "{
  \"toto\": \"text\"
}"
}

@test "_json_add_value_in_array" {
  IFS=''
  run echo $(_json_add_value_in_array "{}" "" "toto" "tutu" )
  assert_output "{
  \"toto\": [
    \"tutu\"
  ]
}"
}

@test "_json_remove_key" {
  IFS=''
  run echo $(_json_remove_key "{ \"toto\": \"tutu\"}" "toto")
  assert_output "{}"
}

@test "_json_replace_key_with_value" {
  IFS=''
  run echo $(_json_replace_key_with_value "{ \"toto\": \"tutu\"}" "toto" "titi")
  assert_output "{
  \"toto\": \"titi\"
}"
}

@test "_json_get_value_from_key" {
  IFS=''
  run echo $(_json_get_value_from_key "{ \"toto\": \"tutu\"}" "toto")
  assert_output "tutu"
}

@test "_json_get_value_from_key => string null value" {
  run _json_get_value_from_key '{"key":"null"}' "key"
  assert_success
  assert_output "null"
}

@test "_json_get_value_from_key => JSON null value" {
  run _json_get_value_from_key '{"key":null}' "key"
  assert_failure
}

@test "_json_get_value_from_key => missing key" {
  run _json_get_value_from_key '{"key":"val"}' "other"
  assert_failure
}

@test "_json_get_value_from_key => non-null false/zero/empty values" {
  run _json_get_value_from_key '{"a":false}' "a"
  assert_success
  assert_output "false"
  run _json_get_value_from_key '{"b":0}' "b"
  assert_success
  assert_output "0"
  run _json_get_value_from_key '{"c":""}' "c"
  assert_success
  assert_output ""
}

@test "_json_get_value_from_key => nested path" {
  run _json_get_value_from_key '{"a":{"b":"deep"}}' "a.b"
  assert_success
  assert_output "deep"
}

@test "_json_get_value_from_array => all elements" {
  run _json_get_value_from_array '{"content":{"sections":[{"dashboardId":"x","name":"Inv"},{"dashboardId":"y","name":"Cap"}]}}' "content.sections" "" "" "name"
  assert_success
  assert_output "Inv
Cap"
}

@test "_json_get_value_from_array => filtered" {
  run _json_get_value_from_array '{"content":{"sections":[{"dashboardId":"x","name":"Inv"},{"dashboardId":"y","name":"Cap"}]}}' "content.sections" "dashboardId" "x" "name"
  assert_success
  assert_output "Inv"
}

@test "_json_get_value_from_array => empty array" {
  run _json_get_value_from_array '{"content":{"sections":[]}}' "content.sections" "" "" "name"
  assert_success
  assert_output ""
}

@test "_json_get_value_from_array => missing path" {
  run _json_get_value_from_array '{}' "content.sections" "" "" "name"
  assert_success
  assert_output ""
}

@test "_json_get_value_from_array => no match" {
  run _json_get_value_from_array '{"content":{"sections":[{"dashboardId":"x","name":"Inv"}]}}' "content.sections" "dashboardId" "zzz" "name"
  assert_success
  assert_output ""
}

@test "_json_get_value_from_array => missing JSON" {
  run _json_get_value_from_array
  assert_failure
  assert_output --partial "JSON EMPTY"
}

@test "_json_get_value_from_array => missing array path" {
  run _json_get_value_from_array '{"a":1}'
  assert_failure
  assert_output --partial "ARRAY PATH EMPTY"
}

@test "_json_get_value_from_array => missing return key" {
  run _json_get_value_from_array '{"a":1}' "a.b" "" ""
  assert_failure
  assert_output --partial "RETURN KEY EMPTY"
}

####################################################################################################
######################################## ARRAY MANAGEMENT ##########################################
####################################################################################################

@test "_array_print" {
  local __my_array
  __my_array=(obj1 obj2 "obj 3" obj4)
  run _array_print __my_array
  assert_output "[0]:obj1
[1]:obj2
[2]:obj 3
[3]:obj4"
}

@test "_array_print_index" {
  local __my_array
  __my_array=(obj1 obj2 "obj 3" obj4)
  run _array_print_index __my_array "1"
  assert_output "obj2"
}

@test "_array_add" {
  local __my_array
  __my_array=(obj1 obj2 "obj 3" obj4)
  _array_add __my_array "obj 5"
  run _array_print __my_array
  assert_output "[0]:obj1
[1]:obj2
[2]:obj 3
[3]:obj4
[4]:obj 5"
}

@test "_array_remove_last" {
  local __my_array
  __my_array=(obj1 obj2 "obj 3" obj4)
  _array_remove_last __my_array
  run _array_print __my_array
  assert_output "[0]:obj1
[1]:obj2
[2]:obj 3"
}

@test "_array_remove_last on empty array does nothing" {
  local __my_array=()
  local __err
  __err=$(_array_remove_last __my_array 2>&1)
  [ -z "$__err" ]
  [[ "${#__my_array[@]}" -eq 0 ]]
}

@test "_array_remove_index" {
  local __my_array
  __my_array=(obj1 obj2 "obj 3" obj4)
  _array_remove_index __my_array "1"
  run _array_print __my_array
  assert_output "[0]:obj1
[1]:obj 3
[2]:obj4"
}

@test "_array_count_elt" {
  local __my_array
  __my_array=(obj1 obj2 "obj 3" obj4)
  run _array_count_elt __my_array
  assert_output "4"
}

####################################################################################################
####################################################################################################
############################################### GIT ################################################
####################################################################################################

# Creates a git work repo (committed file) with a local bare remote as upstream.
__git_test_init_repo() {
    local __work="$1"
    local __remote="$2"

    git init -q --bare -b main "$__remote"
    git init -q -b main "$__work"
    git -C "$__work" config user.email "test@example.com"
    git -C "$__work" config user.name "Tester"
    git -C "$__work" remote add origin "$__remote"
    echo "hello" > "$__work/file.txt"
    git -C "$__work" add file.txt
    git -C "$__work" commit -q -m "init"
    git -C "$__work" push -q origin main
    git -C "$__work" branch --set-upstream-to=origin/main main
}

@test "_git_upstream => success" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-upstream-ok"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_upstream "$__dir"
    assert_success
    assert_output "origin/main"
}

@test "_git_upstream => no upstream" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-upstream-none"
    git init -q -b main "$__dir"
    git -C "$__dir" config user.email "test@example.com"
    git -C "$__dir" config user.name "Tester"
    echo "hello" > "$__dir/file.txt"
    git -C "$__dir" add file.txt
    git -C "$__dir" commit -q -m "init"

    run _git_upstream "$__dir"
    assert_failure 1
    [[ "$output" == *"UPSTREAM:"* ]]
}

@test "_git_upstream => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-upstream-nogit"
    mkdir -p "$__dir"

    run _git_upstream "$__dir"
    assert_failure 1
    [[ "$output" == *"UPSTREAM:"* ]]
}

@test "_git_upstream => empty dir argument" {
    run _git_upstream ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_remote_url => echoes the URL a remote points at" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-remote-url-https"
    git init -q -b main "$__dir"
    git -C "$__dir" remote add origin "https://github.com/cretinon/mcp.git"

    run _git_remote_url "$__dir" "origin"
    assert_success
    assert_output "https://github.com/cretinon/mcp.git"
}

@test "_git_remote_url => an ssh remote is echoed as it is" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-remote-url-ssh"
    git init -q -b main "$__dir"
    git -C "$__dir" remote add origin "git@github.com:cretinon/mcp.git"

    run _git_remote_url "$__dir" "origin"
    assert_success
    assert_output "git@github.com:cretinon/mcp.git"
}

@test "_git_remote_url => a remote that does not exist returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-remote-url-missing"
    git init -q -b main "$__dir"

    run _git_remote_url "$__dir" "origin"
    assert_failure 1
    [[ "$output" == *"REMOTE: no URL for origin"* ]]
}

@test "_git_remote_url => a directory that is not a git repository returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-remote-url-nogit"
    mkdir -p "$__dir"

    run _git_remote_url "$__dir" "origin"
    assert_failure 1
    [[ "$output" == *"DIR: not a git directory"* ]]
}

@test "_git_remote_url => empty arguments return 10" {
    run _git_remote_url "" "origin"
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]

    run _git_remote_url "$BATS_RUN_TMPDIR" ""
    assert_failure 10
    [[ "$output" == *"REMOTE EMPTY"* ]]
}

@test "_git_remote_url => git not installed" {
    _installed() { return 1; }
    run _git_remote_url "$BATS_RUN_TMPDIR" "origin"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_commits_ahead => 0 ahead" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-ahead-0"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_commits_ahead "$__dir"
    assert_success
    assert_output "0"
}

@test "_git_commits_ahead => 2 ahead" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-ahead-2"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "b" > "$__dir/b.txt"
    git -C "$__dir" add b.txt
    git -C "$__dir" commit -q -m "b"
    echo "c" > "$__dir/c.txt"
    git -C "$__dir" add c.txt
    git -C "$__dir" commit -q -m "c"

    run _git_commits_ahead "$__dir"
    assert_success
    assert_output "2"
}

@test "_git_commits_ahead => no upstream" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-ahead-none"
    git init -q -b main "$__dir"
    git -C "$__dir" config user.email "test@example.com"
    git -C "$__dir" config user.name "Tester"
    echo "hello" > "$__dir/file.txt"
    git -C "$__dir" add file.txt
    git -C "$__dir" commit -q -m "init"

    run _git_commits_ahead "$__dir"
    assert_failure 1
    [[ "$output" == *"UPSTREAM:"* ]]
}

@test "_git_commits_ahead => empty dir argument" {
    run _git_commits_ahead ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

# Installs a fake `git` at the head of PATH : it answers the two queries
# `_git_fetch` makes before fetching (`rev-parse` and `remote get-url`), then
# plays the requested FETCH mode (`ok`, `fail` or `hang`). Every call appends its
# argv to <dir>/argv, and the fetch records the environment it received in
# <dir>/env, which is how the injected header is observed without any network.
__git_test_stub() {
    local __dir="$1"
    local __url="$2"
    local __mode="$3"

    mkdir -p "$__dir/bin"
    cat > "$__dir/bin/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$__dir/argv"
case "\$3" in
    rev-parse) echo "origin/main" ;;
    remote) echo "$__url" ;;
    fetch)
        env | grep -E '^(GIT_CONFIG_COUNT|GIT_CONFIG_KEY_0|GIT_CONFIG_VALUE_0|GIT_TERMINAL_PROMPT)=' > "$__dir/env"
        case "$__mode" in
            ok) exit 0 ;;
            fail) exit 128 ;;
            hang) sleep 30 ;;
        esac
        ;;
esac
exit 0
EOF
    chmod +x "$__dir/bin/git"
    PATH="$__dir/bin:$PATH"
}

@test "_git_fetch => fetches a local remote so the upstream is seen fresh" {
    local __dir
    local __other
    __dir="$BATS_RUN_TMPDIR/git-fetch-local"
    __other="$__dir-other"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    git clone -q "$__dir-remote.git" "$__other"
    git -C "$__other" config user.email "test@example.com"
    git -C "$__other" config user.name "Tester"
    echo "world" > "$__other/other.txt"
    git -C "$__other" add other.txt
    git -C "$__other" commit -q -m "other"
    git -C "$__other" push -q origin main

    # the local ref is stale : one fetch is what makes the gap visible
    run _git_commits_behind "$__dir"
    assert_success
    assert_output "0"

    run _git_fetch "$__dir"
    assert_success

    run _git_commits_behind "$__dir"
    assert_success
    assert_output "1"
}

@test "_git_fetch => injects the token header for a github https remote" {
    local __dir
    local __header
    __dir="$BATS_RUN_TMPDIR/git-fetch-header"
    __git_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "ok"
    __header="AUTHORIZATION: basic $(printf 'x-access-token:%s' "dummy_token" | base64 -w0)"

    run _git_fetch "$__dir" "dummy_token" 5
    assert_success

    run cat "$__dir/argv"
    assert_output --partial "fetch --quiet origin"

    run cat "$__dir/env"
    assert_output --partial "GIT_CONFIG_COUNT=1"
    assert_output --partial "GIT_CONFIG_KEY_0=http.extraheader"
    assert_output --partial "GIT_CONFIG_VALUE_0=$__header"
    assert_output --partial "GIT_TERMINAL_PROMPT=0"
}

@test "_git_fetch => no token means no header at all" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-fetch-notoken"
    __git_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "ok"

    run _git_fetch "$__dir"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
    assert_output --partial "GIT_TERMINAL_PROMPT=0"
}

@test "_git_fetch => the token stays away from a remote that is not github https" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-fetch-otherhost"
    __git_test_stub "$__dir" "https://gitlab.example.com/team/proj.git" "ok"

    run _git_fetch "$__dir" "dummy_token" 5
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
}

@test "_git_fetch => a failed fetch returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-fetch-fail"
    __git_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "fail"

    run _git_fetch "$__dir" "dummy_token" 5
    assert_failure 1
}

@test "_git_fetch => a hanging fetch is killed by the timeout and returns 2" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-fetch-hang"
    __git_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "hang"

    run _git_fetch "$__dir" "dummy_token" 1
    assert_failure 2
    [[ "$output" == *"FETCH: timeout"* ]]
}

@test "_git_fetch => no upstream" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-fetch-none"
    git init -q -b main "$__dir"
    git -C "$__dir" config user.email "test@example.com"
    git -C "$__dir" config user.name "Tester"
    echo "hello" > "$__dir/file.txt"
    git -C "$__dir" add file.txt
    git -C "$__dir" commit -q -m "init"

    run _git_fetch "$__dir"
    assert_failure 1
    [[ "$output" == *"UPSTREAM:"* ]]
}

@test "_git_fetch => empty dir argument" {
    run _git_fetch ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_fetch => invalid timeout argument" {
    run _git_fetch "$BATS_RUN_TMPDIR" "" "abc"
    assert_failure 10
    [[ "$output" == *"TIMEOUT:"* ]]
}

@test "_git_fetch => invalid token argument" {
    run _git_fetch "$BATS_RUN_TMPDIR" "dummy token" "5"
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
}

# Installs a fake `git` at the head of PATH for the clone tests : every call
# appends its argv to <dir>/argv and records the credential environment it
# received in <dir>/env, then plays the requested CLONE mode (`ok`, `fail` or
# `hang`). The clone itself is never run, which is how the injected header is
# observed without any network.
__git_clone_test_stub() {
    local __dir="$1"
    local __mode="$2"

    mkdir -p "$__dir/bin"
    cat > "$__dir/bin/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$__dir/argv"
env | grep -E '^(GIT_CONFIG_COUNT|GIT_CONFIG_KEY_0|GIT_CONFIG_VALUE_0|GIT_TERMINAL_PROMPT)=' > "$__dir/env"
case "$__mode" in
    ok) exit 0 ;;
    fail) exit 128 ;;
    hang) exec sleep 30 > /dev/null 2>&1 ;;
esac
EOF
    chmod +x "$__dir/bin/git"
    PATH="$__dir/bin:$PATH"
}

# Same fake `git` as __git_clone_test_stub, but it also answers the three
# queries `_git_pull` makes before pulling (`rev-parse`, `remote get-url` and
# `status --porcelain`, the latter answering a clean work tree). The `noremote`
# mode makes `remote get-url` fail, which is how the missing-URL branch is
# reached without a real remote.
__git_pull_test_stub() {
    local __dir="$1"
    local __url="$2"
    local __mode="$3"

    mkdir -p "$__dir/bin"
    cat > "$__dir/bin/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$__dir/argv"
case "\$3" in
    rev-parse) echo "origin/main" ;;
    remote)
        if [ "$__mode" = "noremote" ]; then exit 1; fi
        echo "$__url"
        ;;
    status) exit 0 ;;
    pull)
        env | grep -E '^(GIT_CONFIG_COUNT|GIT_CONFIG_KEY_0|GIT_CONFIG_VALUE_0|GIT_TERMINAL_PROMPT)=' > "$__dir/env"
        case "$__mode" in
            ok) exit 0 ;;
            fail) exit 128 ;;
            hang) exec sleep 30 > /dev/null 2>&1 ;;
        esac
        ;;
esac
exit 0
EOF
    chmod +x "$__dir/bin/git"
    PATH="$__dir/bin:$PATH"
}

@test "_git_clone => clones a local repository into a new directory" {
    local __dest
    __dest="$BATS_RUN_TMPDIR/git-clone-local"
    __git_test_init_repo "$__dest-seed" "$__dest-remote.git"

    run _git_clone "$__dest-remote.git" "" "" "$__dest"
    assert_success
    [[ -f "$__dest/file.txt" ]]
}

@test "_git_clone => the credentials travel as a basic extraheader for an https url" {
    local __dir
    local __header
    __dir="$BATS_RUN_TMPDIR/git-clone-header"
    __git_clone_test_stub "$__dir" "ok"
    __header="AUTHORIZATION: basic $(printf 'mock_user:mock_pass' | base64 -w0)"

    run _git_clone "https://github.com/cretinon/private.git" "mock_user" "mock_pass" "$__dir/dest" 5
    assert_success

    run cat "$__dir/argv"
    assert_output --partial "clone --quiet https://github.com/cretinon/private.git $__dir/dest"
    refute_output --partial "mock_pass"

    run cat "$__dir/env"
    assert_output --partial "GIT_CONFIG_COUNT=1"
    assert_output --partial "GIT_CONFIG_KEY_0=http.extraheader"
    assert_output --partial "GIT_CONFIG_VALUE_0=$__header"
    assert_output --partial "GIT_TERMINAL_PROMPT=0"
}

@test "_git_clone => no credentials means no header at all" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-nocreds"
    __git_clone_test_stub "$__dir" "ok"

    run _git_clone "https://github.com/cretinon/mcp.git" "" "" "$__dir/dest"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
    assert_output --partial "GIT_TERMINAL_PROMPT=0"
}

@test "_git_clone => the credentials stay away from an url that is not https" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-ssh"
    __git_clone_test_stub "$__dir" "ok"

    run _git_clone "git@github.com:cretinon/private.git" "mock_user" "mock_pass" "$__dir/dest"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
}

@test "_git_clone => the credentials stay away from an https url that is not github" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-gitlab"
    __git_clone_test_stub "$__dir" "ok"

    run _git_clone "https://gitlab.example.com/team/private.git" "mock_user" "mock_pass" "$__dir/dest"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
}

@test "_git_clone => an existing empty destination is used" {
    local __dest
    __dest="$BATS_RUN_TMPDIR/git-clone-emptydest"
    __git_test_init_repo "$__dest-seed" "$__dest-remote.git"
    mkdir -p "$__dest"

    run _git_clone "$__dest-remote.git" "" "" "$__dest"
    assert_success
    [[ -f "$__dest/file.txt" ]]
}

@test "_git_clone => a destination that is a regular file returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-filedest"
    mkdir -p "$__dir"
    echo "keep" > "$__dir/dest"

    run _git_clone "$__dir-remote.git" "" "" "$__dir/dest"
    assert_failure 1
    [[ "$output" == *"DEST: not a directory"* ]]
}

@test "_git_clone => a password holding a colon is accepted" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-passcolon"
    __git_clone_test_stub "$__dir" "ok"

    run _git_clone "https://github.com/cretinon/private.git" "mock_user" "mock:pass" "$__dir/dest"
    assert_success

    run cat "$__dir/argv"
    refute_output --partial "mock:pass"
}

@test "_git_clone => base64 not installed returns 10" {
    _installed() { [ "$1" != "base64" ]; }
    run _git_clone "https://github.com/cretinon/private.git" "mock_user" "mock_pass" "$BATS_RUN_TMPDIR/git-clone-nob64"
    assert_failure 10
    [[ "$output" == *"BASE64: not found"* ]]
}

@test "_git_clone => a destination that is not empty returns 1 and keeps its content" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-notempty"
    mkdir -p "$__dir/dest"
    echo "keep" > "$__dir/dest/file.txt"

    run _git_clone "$__dir-remote.git" "" "" "$__dir/dest"
    assert_failure 1
    [[ "$output" == *"DEST: not empty"* ]]
    [[ -f "$__dir/dest/file.txt" ]]
}

@test "_git_clone => a failed clone returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-fail"
    __git_clone_test_stub "$__dir" "fail"

    run _git_clone "https://github.com/cretinon/mcp.git" "" "" "$__dir/dest"
    assert_failure 1
    [[ "$output" == *"CLONE: failed"* ]]
}

@test "_git_clone => a hanging clone is killed by the timeout and returns 2" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-clone-hang"
    __git_clone_test_stub "$__dir" "hang"

    run _git_clone "https://github.com/cretinon/mcp.git" "" "" "$__dir/dest" 1
    assert_failure 2
    [[ "$output" == *"CLONE: timeout"* ]]
}

@test "_git_clone => empty repo or dest returns 10" {
    run _git_clone "" "" "" "$BATS_RUN_TMPDIR/git-clone-empty"
    assert_failure 10
    [[ "$output" == *"REPO EMPTY"* ]]

    run _git_clone "https://github.com/cretinon/mcp.git" "" "" ""
    assert_failure 10
    [[ "$output" == *"DEST EMPTY"* ]]
}

@test "_git_clone => half a credential pair returns 10" {
    run _git_clone "https://github.com/cretinon/mcp.git" "mock_user" "" "$BATS_RUN_TMPDIR/git-clone-half-user"
    assert_failure 10
    [[ "$output" == *"CREDENTIALS:"* ]]

    run _git_clone "https://github.com/cretinon/mcp.git" "" "mock_pass" "$BATS_RUN_TMPDIR/git-clone-half-pass"
    assert_failure 10
    [[ "$output" == *"CREDENTIALS:"* ]]
}

@test "_git_clone => a credential holding a colon or a control character returns 10" {
    run _git_clone "https://github.com/cretinon/mcp.git" "mock:user" "mock_pass" "$BATS_RUN_TMPDIR/git-clone-colon"
    assert_failure 10
    [[ "$output" == *"CREDENTIALS:"* ]]

    run _git_clone "https://github.com/cretinon/mcp.git" "mock_user" $'mock_pass\n' "$BATS_RUN_TMPDIR/git-clone-newline"
    assert_failure 10
    [[ "$output" == *"CREDENTIALS:"* ]]
}

@test "_git_clone => invalid timeout argument" {
    run _git_clone "https://github.com/cretinon/mcp.git" "" "" "$BATS_RUN_TMPDIR/git-clone-tmo" "abc"
    assert_failure 10
    [[ "$output" == *"TIMEOUT:"* ]]
}

@test "_git_clone => git not installed" {
    _installed() { return 1; }
    run _git_clone "https://github.com/cretinon/mcp.git" "" "" "$BATS_RUN_TMPDIR/git-clone-nogit"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_pull => fast-forwards the branch from its upstream" {
    local __dir
    local __other
    __dir="$BATS_RUN_TMPDIR/git-pull-ff"
    __other="$__dir-other"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    git clone -q "$__dir-remote.git" "$__other"
    git -C "$__other" config user.email "test@example.com"
    git -C "$__other" config user.name "Tester"
    echo "world" > "$__other/other.txt"
    git -C "$__other" add other.txt
    git -C "$__other" commit -q -m "other"
    git -C "$__other" push -q origin main

    run _git_pull "git-pull-ff-remote.git" "" "" "$__dir"
    assert_success
    [[ -f "$__dir/other.txt" ]]
}

@test "_git_pull => a diverged history fails instead of merging" {
    local __dir
    local __other
    __dir="$BATS_RUN_TMPDIR/git-pull-diverge"
    __other="$__dir-other"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    git clone -q "$__dir-remote.git" "$__other"
    git -C "$__other" config user.email "test@example.com"
    git -C "$__other" config user.name "Tester"
    echo "world" > "$__other/other.txt"
    git -C "$__other" add other.txt
    git -C "$__other" commit -q -m "other"
    git -C "$__other" push -q origin main
    echo "local" > "$__dir/local.txt"
    git -C "$__dir" add local.txt
    git -C "$__dir" commit -q -m "local"

    run _git_pull "git-pull-diverge-remote.git" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"PULL: failed"* ]]
    [[ ! -f "$__dir/other.txt" ]]
}

@test "_git_pull => uncommitted changes are refused before any pull" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-dirty"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "dirty" >> "$__dir/file.txt"

    run _git_pull "git-pull-dirty-remote.git" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"DIRTY:"* ]]
}

@test "_git_pull => a repository name absent from the upstream url returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-name"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_pull "another-project" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"REPO: another-project does not appear"* ]]
}

@test "_git_pull => a repository name holding a character outside the allowed set returns 10" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-shape"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_pull "git*pull*" "" "" "$__dir"
    assert_failure 10
    [[ "$output" == *"REPO: unexpected character"* ]]

    run _git_pull "git pull" "" "" "$__dir"
    assert_failure 10
    [[ "$output" == *"REPO: unexpected character"* ]]
}

@test "_git_pull => a bad credential pair is refused before any git command runs" {
    run _git_pull "mcp" "mock_user" "" "/nonexistent/repo"
    assert_failure 10
    [[ "$output" == *"CREDENTIALS:"* ]]
}

@test "_git_pull => no upstream returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-none"
    git init -q -b main "$__dir"
    git -C "$__dir" config user.email "test@example.com"
    git -C "$__dir" config user.name "Tester"
    echo "hello" > "$__dir/file.txt"
    git -C "$__dir" add file.txt
    git -C "$__dir" commit -q -m "init"

    run _git_pull "mcp" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"UPSTREAM:"* ]]
}

@test "_git_pull => not a git work tree returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-nogit"
    mkdir -p "$__dir"

    run _git_pull "mcp" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"DIR: not a git work tree"* ]]
}

@test "_git_pull => the credentials travel as a basic extraheader for an https url" {
    local __dir
    local __header
    __dir="$BATS_RUN_TMPDIR/git-pull-header"
    __git_pull_test_stub "$__dir" "https://github.com/cretinon/private.git" "ok"
    __header="AUTHORIZATION: basic $(printf 'mock_user:mock_pass' | base64 -w0)"

    run _git_pull "private" "mock_user" "mock_pass" "$__dir" 5
    assert_success

    run cat "$__dir/argv"
    assert_output --partial "pull --ff-only --quiet origin main"
    refute_output --partial "mock_pass"

    run cat "$__dir/env"
    assert_output --partial "GIT_CONFIG_KEY_0=http.extraheader"
    assert_output --partial "GIT_CONFIG_VALUE_0=$__header"
    assert_output --partial "GIT_TERMINAL_PROMPT=0"
}

@test "_git_pull => no credentials means no header at all" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-nocreds"
    __git_pull_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "ok"

    run _git_pull "mcp" "" "" "$__dir"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
    assert_output --partial "GIT_TERMINAL_PROMPT=0"
}

@test "_git_pull => the credentials stay away from an upstream url that is not https" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-ssh"
    __git_pull_test_stub "$__dir" "git@github.com:cretinon/private.git" "ok"

    run _git_pull "private" "mock_user" "mock_pass" "$__dir"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
}

@test "_git_pull => the credentials stay away from an https url that is not github" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-gitlab"
    __git_pull_test_stub "$__dir" "https://gitlab.example.com/team/private.git" "ok"

    run _git_pull "private" "mock_user" "mock_pass" "$__dir"
    assert_success

    run cat "$__dir/env"
    refute_output --partial "GIT_CONFIG_COUNT"
}

@test "_git_pull => an upstream remote without a URL returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-noremote"
    __git_pull_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "noremote"

    run _git_pull "mcp" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"REMOTE:"* ]]
}

@test "_git_pull => base64 not installed returns 10" {
    _installed() { [ "$1" != "base64" ]; }
    run _git_pull "mcp" "mock_user" "mock_pass" "$BATS_RUN_TMPDIR/git-pull-nob64"
    assert_failure 10
    [[ "$output" == *"BASE64: not found"* ]]
}

@test "_git_pull => a failed pull returns 1" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-fail"
    __git_pull_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "fail"

    run _git_pull "mcp" "" "" "$__dir"
    assert_failure 1
    [[ "$output" == *"PULL: failed"* ]]
}

@test "_git_pull => a hanging pull is killed by the timeout and returns 2" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-hang"
    __git_pull_test_stub "$__dir" "https://github.com/cretinon/mcp.git" "hang"

    run _git_pull "mcp" "" "" "$__dir" 1
    assert_failure 2
    [[ "$output" == *"PULL: timeout"* ]]
}

@test "_git_pull => empty repo or dir returns 10" {
    run _git_pull "" "" "" "$BATS_RUN_TMPDIR/git-pull-empty"
    assert_failure 10
    [[ "$output" == *"REPO EMPTY"* ]]

    run _git_pull "mcp" "" "" ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_pull => invalid timeout argument" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-pull-tmo"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_pull "git-pull-tmo-remote.git" "" "" "$__dir" "abc"
    assert_failure 10
    [[ "$output" == *"TIMEOUT:"* ]]
}

@test "_git_pull => git not installed" {
    _installed() { return 1; }
    run _git_pull "mcp" "" "" "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_commits_behind => 0 behind" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-behind-0"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_commits_behind "$__dir"
    assert_success
    assert_output "0"
}

@test "_git_commits_behind => 2 behind" {
    local __dir
    local __other
    __dir="$BATS_RUN_TMPDIR/git-behind-2"
    __other="$__dir-other"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    git clone -q "$__dir-remote.git" "$__other"
    git -C "$__other" config user.email "test@example.com"
    git -C "$__other" config user.name "Tester"
    echo "b" > "$__other/b.txt"
    git -C "$__other" add b.txt
    git -C "$__other" commit -q -m "b"
    echo "c" > "$__other/c.txt"
    git -C "$__other" add c.txt
    git -C "$__other" commit -q -m "c"
    git -C "$__other" push -q origin main

    run _git_fetch "$__dir"
    assert_success

    run _git_commits_behind "$__dir"
    assert_success
    assert_output "2"
}

@test "_git_commits_behind => no upstream" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-behind-none"
    git init -q -b main "$__dir"
    git -C "$__dir" config user.email "test@example.com"
    git -C "$__dir" config user.name "Tester"
    echo "hello" > "$__dir/file.txt"
    git -C "$__dir" add file.txt
    git -C "$__dir" commit -q -m "init"

    run _git_commits_behind "$__dir"
    assert_failure 1
    [[ "$output" == *"UPSTREAM:"* ]]
}

@test "_git_commits_behind => empty dir argument" {
    run _git_commits_behind ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_staged_shortstat => staged changes" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-shortstat-staged"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "world" > "$__dir/file.txt"
    git -C "$__dir" add file.txt

    run _git_staged_shortstat "$__dir"
    assert_success
    [[ "$output" == *"file changed"* ]]
}

@test "_git_staged_shortstat => nothing staged" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-shortstat-empty"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_staged_shortstat "$__dir"
    assert_success
    assert_output ""
}

@test "_git_staged_shortstat => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-shortstat-nogit"
    mkdir -p "$__dir"

    run _git_staged_shortstat "$__dir"
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_staged_shortstat => empty dir argument" {
    run _git_staged_shortstat ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_staged_stat => staged changes" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-stat-staged"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "world" > "$__dir/file.txt"
    git -C "$__dir" add file.txt

    run _git_staged_stat "$__dir"
    assert_success
    [[ "$output" == *"file.txt"* ]]
}

@test "_git_staged_stat => nothing staged" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-stat-empty"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_staged_stat "$__dir"
    assert_success
    assert_output ""
}

@test "_git_staged_stat => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-stat-nogit"
    mkdir -p "$__dir"

    run _git_staged_stat "$__dir"
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_staged_stat => empty dir argument" {
    run _git_staged_stat ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_is_work_tree => in a git repo" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-isworktree-ok"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_is_work_tree "$__dir"
    assert_success
}

@test "_git_is_work_tree => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-isworktree-nogit"
    mkdir -p "$__dir"

    run _git_is_work_tree "$__dir"
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_is_work_tree => empty dir argument" {
    run _git_is_work_tree ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_porcelain_status => clean" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-porcelain-clean"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_porcelain_status "$__dir"
    assert_success
    assert_output ""
}

@test "_git_porcelain_status => dirty" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-porcelain-dirty"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "change" >> "$__dir/file.txt"

    run _git_porcelain_status "$__dir"
    assert_success
    [[ "$output" == *"file.txt"* ]]
}

@test "_git_porcelain_status => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-porcelain-nogit"
    mkdir -p "$__dir"

    run _git_porcelain_status "$__dir"
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_porcelain_status => empty dir argument" {
    run _git_porcelain_status ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_diff => HEAD with unstaged changes" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-diff-head"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "change" >> "$__dir/file.txt"

    run _git_diff "$__dir" HEAD
    assert_success
    [[ "$output" == *"diff --git"* ]]
    [[ "$output" == *"file.txt"* ]]
}

@test "_git_diff => --cached with staged changes" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-diff-cached"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "change" >> "$__dir/file.txt"
    git -C "$__dir" add file.txt

    run _git_diff "$__dir" --cached
    assert_success
    [[ "$output" == *"diff --git"* ]]
    [[ "$output" == *"file.txt"* ]]
}

@test "_git_diff => plain with unstaged changes" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-diff-plain"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "change" >> "$__dir/file.txt"

    run _git_diff "$__dir"
    assert_success
    [[ "$output" == *"diff --git"* ]]
    [[ "$output" == *"file.txt"* ]]
}

@test "_git_diff => no changes (empty)" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-diff-empty"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_diff "$__dir" HEAD
    assert_success
    assert_output ""
}

@test "_git_diff => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-diff-nogit"
    mkdir -p "$__dir"

    run _git_diff "$__dir" HEAD
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_diff => empty dir argument" {
    run _git_diff ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_add => stages a modified file" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-add-staged"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "change" >> "$__dir/file.txt"

    run _git_add "$__dir"
    assert_success

    run _git_porcelain_status "$__dir"
    assert_success
    [[ "$output" == *"M  file.txt"* ]]
}

@test "_git_add => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-add-nogit"
    mkdir -p "$__dir"

    run _git_add "$__dir"
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_add => empty dir argument" {
    run _git_add ""
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_commit => commits staged changes" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-commit-ok"
    __git_test_init_repo "$__dir" "$__dir-remote.git"
    echo "change" >> "$__dir/file.txt"
    git -C "$__dir" add file.txt

    run _git_commit "$__dir" "my commit message"
    assert_success
    [[ "$output" == *"my commit message"* ]]

    run git -C "$__dir" log -1 --format=%s
    assert_output "my commit message"
}

@test "_git_commit => empty message argument" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-commit-nomsg"
    __git_test_init_repo "$__dir" "$__dir-remote.git"

    run _git_commit "$__dir" ""
    assert_failure 10
    [[ "$output" == *"MESSAGE EMPTY"* ]]
}

@test "_git_commit => not a git directory" {
    local __dir
    __dir="$BATS_RUN_TMPDIR/git-commit-nogit"
    mkdir -p "$__dir"

    run _git_commit "$__dir" "msg"
    assert_failure 1
    [[ "$output" == *"GIT:"* ]]
}

@test "_git_commit => empty dir argument" {
    run _git_commit "" "msg"
    assert_failure 10
    [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_git_upstream => git not installed" {
    _installed() { return 1; }
    run _git_upstream "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_commits_ahead => git not installed" {
    _installed() { return 1; }
    run _git_commits_ahead "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_fetch => git not installed" {
    _installed() { return 1; }
    run _git_fetch "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_commits_behind => git not installed" {
    _installed() { return 1; }
    run _git_commits_behind "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_staged_shortstat => git not installed" {
    _installed() { return 1; }
    run _git_staged_shortstat "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_staged_stat => git not installed" {
    _installed() { return 1; }
    run _git_staged_stat "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_is_work_tree => git not installed" {
    _installed() { return 1; }
    run _git_is_work_tree "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_porcelain_status => git not installed" {
    _installed() { return 1; }
    run _git_porcelain_status "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_diff => git not installed" {
    _installed() { return 1; }
    run _git_diff "$BATS_RUN_TMPDIR" HEAD
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_add => git not installed" {
    _installed() { return 1; }
    run _git_add "$BATS_RUN_TMPDIR"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

@test "_git_commit => git not installed" {
    _installed() { return 1; }
    run _git_commit "$BATS_RUN_TMPDIR" "msg"
    assert_failure 10
    [[ "$output" == *"GIT: not found"* ]]
}

####################################################################################################
####################################################################################################
######################################### GITHUB ISSUES ############################################
####################################################################################################

@test "_git_token_check => accepts a token shaped like a GitHub token" {
    run _git_token_check "dummy_token"
    assert_success
    assert_output ""
}

@test "_git_token_check => refuses an empty or malformed token" {
    run _git_token_check ""
    assert_failure

    run _git_token_check "dummy token"
    assert_failure

    run _git_token_check "dummy:token"
    assert_failure
}

@test "_git_issue_create => the token stays out of the telemetry trace" {
    # `_func_start ""` on the handler and on `_curl` are the two guards against a
    # leak: the trace names the function and its (empty) arguments, never the call
    DEBUG=true
    VERBOSE=true
    _curl() { printf '%s' '{"number":12,"title":"Fix the parser","html_url":"https://github.com/cretinon/mcp/issues/12"}'; }

    run _git_issue_create "cretinon/mcp" "Fix the parser" "" "dummy_token"
    assert_success
    refute_output --partial "dummy_token"
    [[ "$output" == *"_git_issue_create > Start > no args"* ]]
}

@test "_git_issue_headers => the token, the media type and the api version travel in one argument" {
    run _git_issue_headers "dummy_token"
    assert_success
    assert_line --partial 'Authorization: Bearer dummy_token'
    assert_line --partial 'Accept: application/vnd.github+json'
    assert_line --partial 'X-GitHub-Api-Version: 2022-11-28'
}

@test "_git_issue_headers => an unusable token returns 10 and reaches no network" {
    run _git_issue_headers "dummy token"
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
}

@test "_git_issue_create => creates the issue with a mocked GitHub API response" {
    _curl() {
        printf '%s\n' "$@" | tr -d '\r' > "$BATS_RUN_TMPDIR/curl-args-create"
        printf '%s' '{"number":12,"title":"Fix the parser","html_url":"https://github.com/cretinon/mcp/issues/12"}'
    }

    run _git_issue_create "cretinon/mcp" "Fix the parser" "steps" "dummy_token"
    assert_success
    assert_output --partial 'Created issue #12 in cretinon/mcp: Fix the parser'
    assert_output --partial 'https://github.com/cretinon/mcp/issues/12'
    assert_output --partial 'Source: POST https://api.github.com/repos/cretinon/mcp/issues'

    run cat "$BATS_RUN_TMPDIR/curl-args-create"
    assert_success
    assert_line --index 0 'POST'
    assert_line --index 1 'https://api.github.com/repos/cretinon/mcp/issues'
    assert_line --index 2 'Authorization: Bearer dummy_token'
    assert_line --index 3 'Accept: application/vnd.github+json'
    assert_line --index 4 'X-GitHub-Api-Version: 2022-11-28'
    assert_line --index 5 'Content-Type: application/json'
    assert_line --index 6 '{"title":"Fix the parser","body":"steps"}'
}

@test "_git_issue_create => no body means no body key in the payload" {
    _curl() {
        printf '%s\n' "$@" | tr -d '\r' > "$BATS_RUN_TMPDIR/curl-args-create-nobody"
        printf '%s' '{"number":12,"title":"Fix the parser","html_url":"https://github.com/cretinon/mcp/issues/12"}'
    }

    run _git_issue_create "cretinon/mcp" "Fix the parser" "" "dummy_token"
    assert_success

    run cat "$BATS_RUN_TMPDIR/curl-args-create-nobody"
    assert_success
    assert_line --index 6 '{"title":"Fix the parser"}'
}

@test "_git_issue_create => empty repo or empty title returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_create "" "Fix the parser" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: empty"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_create "cretinon/mcp" "" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"TITLE: empty"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_create => a repo that is not owner/name returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    # a repo left unguarded would rewrite the request path of api.github.com
    run _git_issue_create "cretinon/mcp?per_page=1" "Fix the parser" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: expected owner/name: cretinon/mcp?per_page=1"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_create "../../shell" "Fix the parser" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: expected owner/name: ../../shell"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_create => an unusable token returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_create "cretinon/mcp" "Fix the parser" "" ""
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_create "cretinon/mcp" "Fix the parser" "" "dummy token"
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_create => request failure returns 1" {
    _curl() { return 1; }

    run _git_issue_create "cretinon/mcp" "Fix the parser" "" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: creating the issue failed"* ]]
    refute_output --partial "dummy_token"
}

@test "_git_issue_create => unreadable answer returns 1" {
    _curl() { printf '%s' 'this is not json'; }

    run _git_issue_create "cretinon/mcp" "Fix the parser" "" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable answer"* ]]
}

@test "_git_issue_list => lists the issues with a mocked GitHub API response" {
    _curl() {
        printf '%s' '[{"number":7,"state":"open","title":"Body read","comments":2,"html_url":"https://github.com/cretinon/mcp/issues/7"},{"number":6,"state":"closed","title":"Older","comments":0,"html_url":"https://github.com/cretinon/mcp/issues/6"}]'
    }

    run _git_issue_list "cretinon/mcp" "" "" "dummy_token"
    assert_success
    assert_output --partial '2 issue(s) in cretinon/mcp (state: open), newest first:'
    assert_output --partial '#7 [open] Body read (2 comment(s))'
    assert_output --partial '#6 [closed] Older (0 comment(s))'
    assert_output --partial 'Source: GET https://api.github.com/repos/cretinon/mcp/issues?state=open&per_page=20&sort=created&direction=desc'
}

@test "_git_issue_list => passes the state and the limit to the API" {
    _curl() {
        printf '%s\n' "$@" | tr -d '\r' > "$BATS_RUN_TMPDIR/curl-args-list"
        printf '%s' '[]'
    }

    run _git_issue_list "cretinon/mcp" "all" "5" "dummy_token"
    assert_success
    assert_output --partial 'state: all'

    run cat "$BATS_RUN_TMPDIR/curl-args-list"
    assert_success
    assert_line --index 1 'https://api.github.com/repos/cretinon/mcp/issues?state=all&per_page=5&sort=created&direction=desc'
}

@test "_git_issue_list => a limit over 100 is capped" {
    _curl() {
        printf '%s\n' "$@" > "$BATS_RUN_TMPDIR/curl-args-list-cap"
        printf '%s' '[]'
    }

    run _git_issue_list "cretinon/mcp" "" "500" "dummy_token"
    assert_success

    run cat "$BATS_RUN_TMPDIR/curl-args-list-cap"
    assert_success
    assert_output --partial 'per_page=100'
}

@test "_git_issue_list => an empty repository answers an explicit line" {
    _curl() { printf '%s' '[]'; }

    run _git_issue_list "cretinon/mcp" "" "" "dummy_token"
    assert_success
    assert_output --partial 'No issue in cretinon/mcp (state: open).'
    assert_output --partial 'Source: GET'
}

@test "_git_issue_list => an unsupported state returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_list "cretinon/mcp" "pending" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"STATE: unsupported value: pending"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_list => a limit that is not a positive integer returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_list "cretinon/mcp" "" "abc" "dummy_token"
    assert_failure 10
    [[ "$output" == *"LIMIT: expected a positive integer: abc"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_list "cretinon/mcp" "" "0" "dummy_token"
    assert_failure 10
    [[ "$output" == *"LIMIT: expected a positive integer: 0"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_list => empty repo returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_list "" "" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: empty"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_list => a repo that is not owner/name returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_list "cretinon/mcp?per_page=1" "" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: expected owner/name: cretinon/mcp?per_page=1"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_list => an unusable token returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_list "cretinon/mcp" "" "" ""
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_list => an answer that is not a list returns 1" {
    # a GitHub error envelope is an object, not the array the endpoint answers
    _curl() { printf '%s' '{"message":"Validation Failed","errors":[]}'; }

    run _git_issue_list "cretinon/mcp" "" "" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable answer"* ]]
    refute_output --partial "dummy_token"
}

@test "_git_issue_list => a list that cannot be rendered returns 1" {
    # an array of scalars is counted but has no number/title to render: without
    # the guard the answer would announce "2 issue(s)" over an empty list
    _curl() { printf '%s' '[1,2]'; }

    run _git_issue_list "cretinon/mcp" "" "" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable issue lines"* ]]
    refute_output --partial "issue(s) in cretinon/mcp"
}

@test "_git_issue_list => request failure returns 1" {
    _curl() { return 1; }

    run _git_issue_list "cretinon/mcp" "" "" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: listing the issues failed"* ]]
    refute_output --partial "dummy_token"
}

@test "_git_issue_close => closes the issue with a mocked GitHub API response" {
    _curl() {
        printf '%s\n' "$@" | tr -d '\r' > "$BATS_RUN_TMPDIR/curl-args-close"
        printf '%s' '{"number":12,"title":"A bug","state":"closed","html_url":"https://github.com/cretinon/mcp/issues/12"}'
    }

    run _git_issue_close "cretinon/mcp" "12" "dummy_token"
    assert_success
    assert_output --partial 'Closed issue #12 in cretinon/mcp: A bug [closed]'
    assert_output --partial 'Source: PATCH https://api.github.com/repos/cretinon/mcp/issues/12'

    run cat "$BATS_RUN_TMPDIR/curl-args-close"
    assert_success
    assert_line --index 0 'PATCH'
    assert_line --index 1 'https://api.github.com/repos/cretinon/mcp/issues/12'
    assert_line --index 2 'Authorization: Bearer dummy_token'
    assert_line --index 5 'Content-Type: application/json'
    assert_line --index 6 '{"state":"closed"}'
}

@test "_git_issue_close => a number that is not an issue number returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_close "cretinon/mcp" "not-a-number" "dummy_token"
    assert_failure 10
    [[ "$output" == *"NUMBER: expected a positive integer: not-a-number"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_close "cretinon/mcp" "0" "dummy_token"
    assert_failure 10
    [[ "$output" == *"NUMBER: expected a positive integer: 0"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_close => empty repo returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_close "" "12" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: empty"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_close => a repo that is not owner/name returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_close "cretinon/mcp?per_page=1" "12" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: expected owner/name: cretinon/mcp?per_page=1"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_close => an unusable token returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_close "cretinon/mcp" "12" ""
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_close "cretinon/mcp" "12" "dummy token"
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_close => request failure returns 1" {
    _curl() { return 1; }

    run _git_issue_close "cretinon/mcp" "12" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: closing the issue failed"* ]]
    refute_output --partial "dummy_token"
}

@test "_git_issue_close => unreadable answer returns 1" {
    _curl() { printf '%s' 'this is not json'; }

    run _git_issue_close "cretinon/mcp" "12" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable answer"* ]]
}

@test "_git_issue_read => reads the issue and its comments with a mocked GitHub API response" {
    _curl() {
        case "$2" in
            */comments*) printf '%s' '[{"user":{"login":"alice"},"created_at":"2026-03-01T10:00:00Z","body":"hello"}]' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Body read","body":"Body.","comments":1,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[{"name":"bug"}]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_success
    assert_output --partial '#7 [open] Body read'
    assert_output --partial 'Repo: cretinon/mcp'
    assert_output --partial 'Author: cretinon'
    assert_output --partial 'Labels: bug'
    assert_output --partial 'Body.'
    assert_output --partial '--- alice (2026-03-01T10:00:00Z)'
    assert_output --partial 'hello'
    assert_output --partial 'Source: GET https://api.github.com/repos/cretinon/mcp/issues/7'
    assert_output --partial 'Source: GET https://api.github.com/repos/cretinon/mcp/issues/7/comments?per_page=100'
}

@test "_git_issue_read => an issue without comment says so" {
    _curl() {
        case "$2" in
            */comments*) printf '%s' '[]' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Body read","body":"Body.","comments":0,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_success
    assert_output --partial 'No comment on this issue.'
    assert_output --partial 'Labels: none'
}

@test "_git_issue_read => an empty description is reported as such" {
    _curl() {
        case "$2" in
            */comments*) printf '%s' '[]' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Body read","body":"","comments":0,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_success
    assert_output --partial '(no description)'
}

@test "_git_issue_read => a pull request is annotated" {
    _curl() {
        case "$2" in
            */comments*) printf '%s' '[]' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"A pull request","body":"Body.","comments":0,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[],"pull_request":{"url":"https://api.github.com/repos/cretinon/mcp/pulls/7"}}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_success
    assert_output --partial '#7 [open] A pull request [pull request]'
}

@test "_git_issue_read => a full page of comments is reported as truncated" {
    _curl() {
        case "$2" in
            */comments*) jq -n '[range(100) | {user:{login:"alice"},created_at:"2026-03-01T10:00:00Z",body:"hi"}]' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Body read","body":"Body.","comments":100,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_success
    assert_output --partial 'Note: the thread was truncated at the first 100 comments'
}

@test "_git_issue_read => a number that is not an issue number returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_read "cretinon/mcp" "seven" "dummy_token"
    assert_failure 10
    [[ "$output" == *"NUMBER: expected a positive integer: seven"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_read => empty repo returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_read "" "7" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: empty"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_read => a repo that is not owner/name returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_read "cretinon/mcp?per_page=1" "7" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: expected owner/name: cretinon/mcp?per_page=1"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_read => an unusable token returns 10 and reaches no network" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_read "cretinon/mcp" "7" ""
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"
}

@test "_git_issue_read => request failure returns 1" {
    _curl() { return 1 ; }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: reading the issue failed on https://api.github.com/repos/cretinon/mcp/issues/7"* ]]
}

@test "_git_issue_read => a failing comment request returns 1" {
    _curl() {
        case "$2" in
            */comments*) return 1 ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Body read","body":"Body.","comments":1,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: reading the comments failed on https://api.github.com/repos/cretinon/mcp/issues/7/comments?per_page=100"* ]]
}

@test "_git_issue_read => unreadable answers return 1" {
    _curl() {
        case "$2" in
            */comments*) printf '%s' '[]' ;;
            *) printf '%s' 'not json' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable issue"* ]]

    # an answer that is not a list of comments
    _curl() {
        case "$2" in
            */comments*) printf '%s' '{"message":"Not Found"}' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Readable","body":"Body.","comments":0,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable comment list"* ]]

    # a comment whose body cannot be rendered
    _curl() {
        case "$2" in
            */comments*) printf '%s' '[{"user":{"login":"alice"},"created_at":"2026-03-01T10:00:00Z","body":{}}]' ;;
            *) printf '%s' '{"number":7,"state":"open","title":"Readable","body":"Body.","comments":1,"html_url":"https://github.com/cretinon/mcp/issues/7","created_at":"2026-02-27T08:00:00Z","updated_at":"2026-02-27T08:00:00Z","user":{"login":"cretinon"},"labels":[]}' ;;
        esac
    }

    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable comment bodies"* ]]
}

@test "_git_issue_create => jq not installed" {
    _installed() { return 1; }
    run _git_issue_create "cretinon/mcp" "Fix the parser" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"JQ: not found"* ]]
}

@test "_git_issue_list => jq not installed" {
    _installed() { return 1; }
    run _git_issue_list "cretinon/mcp" "" "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"JQ: not found"* ]]
}

@test "_git_issue_read => jq not installed" {
    _installed() { return 1; }
    run _git_issue_read "cretinon/mcp" "7" "dummy_token"
    assert_failure 10
    [[ "$output" == *"JQ: not found"* ]]
}

@test "_git_issue_close => jq not installed" {
    _installed() { return 1; }
    run _git_issue_close "cretinon/mcp" "12" "dummy_token"
    assert_failure 10
    [[ "$output" == *"JQ: not found"* ]]
}

@test "_git_issue_count => counts the open issues of a page and skips the pull requests" {
    _curl() { printf '%s' '[{"number":1},{"number":2},{"number":3,"pull_request":{}}]'; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_success
    assert_output "2"
}

@test "_git_issue_count => follows the pages until one comes back shorter than 100" {
    _curl() {
        printf '%s\n' "$2" >> "$BATS_RUN_TMPDIR/count-urls-pages"
        case "$2" in
            *"&page=1&"*) jq -c -n '[range(100)|{number:1}]' ;;
            *) jq -c -n '[range(5)|{number:2}]' ;;
        esac
    }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_success
    assert_output "105"

    run cat "$BATS_RUN_TMPDIR/count-urls-pages"
    assert_line --partial "&page=1&"
    assert_line --partial "&page=2&"
    refute_output --partial "&page=3&"
}

@test "_git_issue_count => a page made only of pull requests counts zero" {
    _curl() { jq -c -n '[range(3)|{number:1,pull_request:{}}]'; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_success
    assert_output "0"
}

@test "_git_issue_count => the count stops at the tenth page and says so" {
    _curl() { jq -c -n '[range(100)|{number:1}]'; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_success
    assert_output "1000+"
}

@test "_git_issue_count => an answer that is not a list returns 1" {
    _curl() { printf '%s' '{"message":"Not Found"}'; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable answer"* ]]
}

@test "_git_issue_count => a list that cannot be filtered returns 1" {
    _curl() { printf '%s' '[1,2,3]'; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: unreadable issue page"* ]]
}

@test "_git_issue_count => a failing request returns 1" {
    _curl() { return 1; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_failure 1
    [[ "$output" == *"GITHUB: counting the issues failed"* ]]
}

@test "_git_issue_count => a repository, a token or jq refused before any request" {
    _curl() { echo "CURL SHOULD NOT BE CALLED" ; }

    run _git_issue_count "" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: empty"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_count "not-a-repo" "dummy_token"
    assert_failure 10
    [[ "$output" == *"REPO: expected owner/name: not-a-repo"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    run _git_issue_count "cretinon/mcp" "dummy token"
    assert_failure 10
    [[ "$output" == *"TOKEN:"* ]]
    refute_output --partial "CURL SHOULD NOT BE CALLED"

    _installed() { return 1; }

    run _git_issue_count "cretinon/mcp" "dummy_token"
    assert_failure 10
    [[ "$output" == *"JQ: not found"* ]]
}

####################################################################################################
####################################################################################################
############################################### URL ################################################
####################################################################################################

@test "_curl GET wrong url" {
  run _curl "GET" "https://www.gnupgdsdss.org/"
  assert_failure 6
}

@test "_curl => the headers stay out of the telemetry trace" {
    # `$3` and `$4` carry the headers of the caller, among which a bearer token:
    # the trace names the method and the URL, never the arguments
    DEBUG=true
    run _curl "GET" "not-a-url" "Authorization: Bearer dummy_token"
    assert_failure
    refute_output --partial "dummy_token"
    [[ "$output" == *"METHOD:GET"* ]]
    [[ "$output" == *"URL:not-a-url"* ]]
}

@test "_curl => a timeout is reported and returns 28" {
    local __bin
    __bin="$BATS_RUN_TMPDIR/curl-timeout-bin"
    mkdir -p "$__bin"
    printf '#!/bin/sh\nexit 28\n' > "$__bin/curl"
    chmod +x "$__bin/curl"
    PATH="$__bin:$PATH"
    unset CURL_TIMEOUT

    run _curl "GET" "https://api.example.com/resource"
    assert_failure 28
    [[ "$output" == *"CURL_TIMEOUT: timeout after"* ]]
}

@test "_curl => the request is bounded by CURL_TIMEOUT" {
    local __bin
    __bin="$BATS_RUN_TMPDIR/curl-args-bin"
    mkdir -p "$__bin"
    printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "$CURL_ARGS_FILE"\nexit 0\n' > "$__bin/curl"
    chmod +x "$__bin/curl"
    PATH="$__bin:$PATH"
    export CURL_ARGS_FILE="$BATS_RUN_TMPDIR/curl-args"

    # the fallback, then the value the caller gives
    unset CURL_TIMEOUT
    run _curl "GET" "https://api.example.com/resource"
    assert_success

    run cat "$CURL_ARGS_FILE"
    assert_line "--max-time"
    assert_line "10"

    CURL_TIMEOUT=3
    run _curl "GET" "https://api.example.com/resource"
    assert_success

    run cat "$CURL_ARGS_FILE"
    assert_line "--max-time"
    assert_line "3"
}

@test "_curl => a CURL_TIMEOUT that is not a positive integer returns 10" {
    CURL_TIMEOUT="abc"

    run _curl "GET" "https://api.example.com/resource"
    assert_failure 10
    [[ "$output" == *"CURL_TIMEOUT:"* ]]

    CURL_TIMEOUT=0

    run _curl "GET" "https://api.example.com/resource"
    assert_failure 10
    [[ "$output" == *"CURL_TIMEOUT:"* ]]
}

@test "my_warp.sh => exports CURL_TIMEOUT, and a value it is given wins over the default" {
    local __home
    __home="$BATS_RUN_TMPDIR/home-curl-timeout"
    mkdir -p "$__home/conf"
    printf 'MY_GIT_DIR=%s\n' "$MY_GIT_DIR" > "$__home/conf/my_warp.conf"

    # a conf of its own, and no inherited value : the assertion is about the
    # default the wrapper exports, not about this machine's configuration
    run env -u CURL_TIMEOUT HOME="$__home" bash -c 'source "$1" --lib shell >/dev/null 2>&1; printf "%s" "$CURL_TIMEOUT"' _ "$MY_GIT_DIR/shell/code/my_warp.sh"
    assert_output "10"

    run env CURL_TIMEOUT=25 HOME="$__home" bash -c 'source "$1" --lib shell >/dev/null 2>&1; printf "%s" "$CURL_TIMEOUT"' _ "$MY_GIT_DIR/shell/code/my_warp.sh"
    assert_output "25"
}

@test "_curl GET good url with header" {
  run _curl "GET" "https://reqbin.com/echo" "User-Agent:"
  echo $output > /tmp/titi
  result=$(_curl "GET" "https://reqbin.com/echo" "User-Agent:" |md5sum)
#  [ "$result" = "2b50b1818834b647a843cc1861dfe430  -" ]
}

@test "_encode_url" {
  run _encode_url "toto titi & é"
  assert_output 'toto%20titi%20%26%20%C3%A9'
}

@test "_decode_url" {
  run _decode_url "toto%20titi%20%26%20%C3%A9"
  assert_output 'toto titi & é'
}

@test "_curl Fail when METHOD is empty" {
    run _curl "" "http://example.com"
    [ "$status" -eq 10 ]
    [[ "$output" == *"METHOD EMPTY"* ]]
}

@test "_curl Fail when URL is empty" {
    run _curl "GET" ""
    [ "$status" -eq 10 ]
    [[ "$output" == *"URL EMPTY"* ]]
}

@test "_curl Fail when METHOD is invalid" {
    run _curl "INVALID" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Wrong METHOD"* ]]
}

@test "_curl Success with GET and valid URL" {
    # Mock curl to avoid real network calls
    curl() { echo "OK"; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 0 ]
    [[ "$output" == "OK" ]]
}

@test "_curl Fail when response is HTTP 400 (Bad Request)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Bad Request\n400'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"400 Bad Request"* ]]
}

@test "_curl Fail when response is HTTP 401 (Unauthorized)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Unauthorized\n401'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"401 Unauthorized"* ]]
}

@test "_curl Fail when response is HTTP 403 (Forbidden)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Forbidden\n403'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"403 Forbidden"* ]]
}

@test "_curl Fail when response is HTTP 404 (Not Found)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Not Found\n404'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"404 Not Found"* ]]
}

@test "_curl Fail when response is HTTP 500 (Internal Server Error)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Internal Server Error\n500'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"500 Internal Server Error"* ]]
}

@test "_curl Fail when response is HTTP 502 (Bad Gateway)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Bad Gateway\n502'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"502 Bad Gateway"* ]]
}

@test "_curl Fail when response is HTTP 503 (Service Unavailable)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Service Unavailable\n503'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"503 Service Unavailable"* ]]
}

@test "_curl Fail when response is HTTP 504 (Gateway Time-out)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out
    curl() { printf 'Gateway Time-out\n504'; return 0; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 1 ]
    [[ "$output" == *"504 Gateway Time-out"* ]]
}

@test "_curl Fail when response is HTTP 422 (Bad validation rules)" {
    # Mock curl: emit the body followed by the HTTP status code appended by --write-out.
    # curl exits 0 on an HTTP status it received, so a 422 reaches _curl as a success
    # unless the status code appended by --write-out is intercepted: without that
    # branch the body of a refused request is handed over as if it were the answer.
    curl() { printf 'Validation Failed\n422'; return 0; }
    run _curl "POST" "http://example.com" "H1" "H2" "data"
    [ "$status" -eq 1 ]
    [[ "$output" == *"422 Bad validation rules"* ]]
    [[ "$output" != *"Validation Failed"* ]]
}

@test "_curl Fail when curl returns DNS error (code 6)" {
    curl() { echo "DNS error"; return 6; }
    run _curl "GET" "http://example.com"
    [ "$status" -eq 6 ]
    [[ "$output" == *"DNS error for _curl"* ]]
}


####################################################################################################
################################## SEND OTEL NOTIFICATION ##########################################
####################################################################################################

@test "_send_otel_notification Fail when OTEL_ENDPOINT is empty" {
    run _send_otel_notification "" "title" "message"
    [ "$status" -eq 10 ]
    [[ "$output" == *"OTEL_ENDPOINT EMPTY"* ]]
}

@test "_send_otel_notification Fail when TITLE is empty" {
    run _send_otel_notification "http://otel-receiv.example.com:4318" "" "message"
    [ "$status" -eq 10 ]
    [[ "$output" == *"TITLE EMPTY"* ]]
}

@test "_send_otel_notification Fail when MESSAGE is empty" {
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" ""
    [ "$status" -eq 10 ]
    [[ "$output" == *"MESSAGE EMPTY"* ]]
}

@test "_send_otel_notification Fail when a value contains a backslash" {
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" 'C:\temp'
    [ "$status" -eq 10 ]
    [[ "$output" == *"backslash and newline are not allowed"* ]]
}

@test "_send_otel_notification Fail when a value contains a newline" {
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" $'line1\nline2'
    [ "$status" -eq 10 ]
    [[ "$output" == *"backslash and newline are not allowed"* ]]
}

@test "_send_otel_notification Success posts the OTLP payload on the OTLP/HTTP path" {
    # Mock curl to avoid real network calls and capture the argv of the request
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args
    run _send_otel_notification "http://otel-receiv.example.com:4318/" "Backup done" "3 VMs protected" "ERROR" "mcp" "backup-01"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" == *"http://otel-receiv.example.com:4318/v1/logs"* ]]
    [[ "$__args" == *"Content-Type: application/json"* ]]
    [[ "$__args" == *"Accept: application/json"* ]]
    [[ "$__args" == *'"severityText": "ERROR"'* ]]
    [[ "$__args" == *'"stringValue": "Backup done"'* ]]
    [[ "$__args" == *'"stringValue": "3 VMs protected"'* ]]
    [[ "$__args" == *'"stringValue": "mcp"'* ]]
    [[ "$__args" == *'"stringValue": "backup-01"'* ]]
    [[ "$__args" == *'"stringValue": "notification"'* ]]
}

@test "_send_otel_notification Success strips every trailing slash of the endpoint" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args
    run _send_otel_notification "http://otel-receiv.example.com:4318//" "title" "message"
    [ "$status" -eq 0 ]
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" == *"http://otel-receiv.example.com:4318/v1/logs"* ]]
    [[ "$__args" != *"4318//v1"* ]]
}

@test "_send_otel_notification Success uses the default severity, service and host" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message"
    [ "$status" -eq 0 ]
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" == *'"severityText": "INFO"'* ]]
    [[ "$__args" == *'"stringValue": "service undefined"'* ]]
    [[ "$__args" == *'"stringValue": "hostname undefined"'* ]]
}

@test "_send_otel_notification Success maps the severity text to its OTLP number" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message" "ERROR2"
    [ "$status" -eq 0 ]
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" == *'"severityText": "ERROR2"'* ]]
    [[ "$__args" == *'"severityNumber": 18,'* ]]
}

@test "_send_otel_notification Success maps the severity ranges of the standard names" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __case __args
    for __case in "TRACE 1" "DEBUG 5" "INFO 9" "WARN 13" "ERROR 17" "FATAL 21"; do
        __args=""
        run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message" "${__case%% *}"
        [ "$status" -eq 0 ]
        __args=$(<"$BATS_TEST_TMPDIR/curl_args")
        if [[ "$__args" != *"\"severityNumber\": ${__case##* },"* ]]; then echo "$__args"; return 1; fi
    done
}

@test "_send_otel_notification Success sends the severity number as a JSON number" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message" "FATAL4"
    [ "$status" -eq 0 ]
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" == *'"severityNumber": 24,'* ]]
    [[ "$__args" != *'"severityNumber": "24"'* ]]
}

@test "_send_otel_notification falls back to the ERROR number (17) for any other severity text" {
    curl() {
        while [ $# -gt 0 ]; do
            if [ "$1" = "-d" ] && [ $# -gt 1 ]; then shift; printf '%s' "$1" > "$BATS_TEST_TMPDIR/curl_body"; fi
            shift
        done
        printf '{}'
        return 0
    }
    local __case
    for __case in "info" "NOTICE" "WARNing"; do
        run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message" "$__case"
        [ "$status" -eq 0 ] || { echo "$__case => status=$status"; return 1; }
        run jq -e . "$BATS_TEST_TMPDIR/curl_body"
        [ "$status" -eq 0 ] || { echo "$__case => invalid JSON"; return 1; }
        run cat "$BATS_TEST_TMPDIR/curl_body"
        [[ "$output" == *"\"severityText\": \"$__case\""* ]] || { echo "$output"; return 1; }
        [[ "$output" == *'"severityNumber": 17,'* ]] || { echo "$output"; return 1; }
        [[ "$output" == *'"key": "level", "value": {"stringValue": "error"}'* ]] || { echo "$output"; return 1; }
    done
}

@test "_send_otel_notification Success sends a lower case level field" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message" "ERROR3"
    [ "$status" -eq 0 ]
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" == *'"severityText": "ERROR3"'* ]]
    [[ "$__args" == *'"severityNumber": 19,'* ]]
    [[ "$__args" == *'"key": "level", "value": {"stringValue": "error"}'* ]]
}

@test "_send_otel_notification Success stamps the record with the caller time" {
    curl() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/curl_args"; printf '{}'; return 0; }
    local __args __before __after
    # the decimal separator of EPOCHREALTIME is locale dependent (a comma here): keep the digits
    __before="${EPOCHREALTIME%%[^0-9]*}"
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message"
    [ "$status" -eq 0 ]
    __after="${EPOCHREALTIME%%[^0-9]*}"
    __args=$(<"$BATS_TEST_TMPDIR/curl_args")
    [[ "$__args" =~ \"timeUnixNano\":\ \"[0-9]{19}\" ]]
    [[ "$__args" == *"\"timeUnixNano\": \"$__before"* || "$__args" == *"\"timeUnixNano\": \"$__after"* ]]
}

@test "_send_otel_notification Fail and forward the curl error code" {
    curl() { echo "DNS error"; return 6; }
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message"
    [ "$status" -eq 6 ]
    [[ "$output" == *"OTEL: notification not sent to"* ]]
}

@test "_send_otel_notification Fail and forward the HTTP error status" {
    curl() { printf 'Internal Server Error\n500'; return 0; }
    run _send_otel_notification "http://otel-receiv.example.com:4318" "title" "message"
    [ "$status" -eq 1 ]
    [[ "$output" == *"500 Internal Server Error"* ]]
}


####################################################################################################
################################### SEVERITY NUMBER & SYSLOG #######################################
####################################################################################################

# Turn the journal mirroring on for one test: the flag, plus the stub capturing what logger reads
__syslog_on () {
    SYSLOG=true
    logger() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/logger_args"; cat > "$BATS_TEST_TMPDIR/journal_entry"; return 0; }
}

@test "_severity_number maps the 24 standard names to their OTLP number" {
    local __case
    for __case in TRACE:1 TRACE2:2 TRACE3:3 TRACE4:4 DEBUG:5 DEBUG2:6 DEBUG3:7 DEBUG4:8 \
                  INFO:9 INFO2:10 INFO3:11 INFO4:12 WARN:13 WARN2:14 WARN3:15 WARN4:16 \
                  ERROR:17 ERROR2:18 ERROR3:19 ERROR4:20 FATAL:21 FATAL2:22 FATAL3:23 FATAL4:24; do
        run _severity_number "${__case%%:*}"
        [ "$status" -eq 0 ] || { echo "${__case%%:*} => status=$status"; return 1; }
        [ "$output" = "${__case##*:}" ] || { echo "${__case%%:*} => output=$output"; return 1; }
    done
}

@test "_severity_number Fail when SEVERITY is empty" {
    run _severity_number ""
    [ "$status" -eq 1 ]
}

@test "_severity_number falls back to the ERROR number (17) for any other text" {
    local __case
    for __case in "info" "Info" "NOTICE" "WARNing" "ERR" "CRITICAL"; do
        run _severity_number "$__case"
        [ "$status" -eq 0 ] || { echo "$__case => status=$status"; return 1; }
        [ "$output" = "17" ] || { echo "$__case => output=$output"; return 1; }
    done
}

@test "_syslog writes nothing unless SYSLOG is true" {
    local __case
    for __case in false unset; do
        if [ "$__case" = "false" ]; then SYSLOG=false; else unset SYSLOG; fi
        run _syslog "title" "message" "INFO" "shell"
        [ "$status" -eq 0 ] || { echo "$__case => status=$status"; return 1; }
        [ ! -e "$BATS_TEST_TMPDIR/journal_entry" ] || { echo "$__case => an entry was written"; return 1; }
    done
}

@test "_syslog Success writes the journald entry fields" {
    __syslog_on
    local __args __entry
    run _syslog "Backup done" "3 VMs protected" "ERROR2" "shell"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    __args=$(<"$BATS_TEST_TMPDIR/logger_args")
    __entry=$(<"$BATS_TEST_TMPDIR/journal_entry")
    [[ "$__args" == *"--journald"* ]]
    [[ "$__entry" == *"PRIORITY=3"* ]]
    [[ "$__entry" == *"SYSLOG_IDENTIFIER=shell"* ]]
    [[ "$__entry" == *"EVENT_TYPE=notification"* ]]
    [[ "$__entry" == *"NOTIFICATION_TITLE=Backup done"* ]]
    [[ "$__entry" == *"MESSAGE=3 VMs protected"* ]]
}

@test "_syslog Success folds every severity range into its syslog priority" {
    __syslog_on
    local __case __entry
    for __case in TRACE:7 DEBUG4:7 INFO:6 INFO4:6 WARN:4 WARN4:4 ERROR:3 ERROR4:3 FATAL:2 FATAL4:2; do
        run _syslog "title" "message" "${__case%%:*}"
        [ "$status" -eq 0 ] || { echo "${__case%%:*} => status=$status"; return 1; }
        __entry=$(<"$BATS_TEST_TMPDIR/journal_entry")
        [[ "$__entry" == *"PRIORITY=${__case##*:}"* ]] || { echo "${__case%%:*}: $__entry"; return 1; }
    done
}

@test "_syslog Success uses the default severity and service" {
    __syslog_on
    local __entry
    run _syslog "title" "message"
    [ "$status" -eq 0 ]
    __entry=$(<"$BATS_TEST_TMPDIR/journal_entry")
    [[ "$__entry" == *"PRIORITY=6"* ]]
    [[ "$__entry" == *"SYSLOG_IDENTIFIER=service undefined"* ]]
}

@test "_syslog Success keeps the newlines of the message" {
    __syslog_on
    local __entry
    run _syslog "title" $'line1\nline2' "INFO" "shell"
    [ "$status" -eq 0 ]
    __entry=$(<"$BATS_TEST_TMPDIR/journal_entry")
    [[ "$__entry" == *"MESSAGE=line1"*"MESSAGE=line2"* ]]
}

@test "_syslog Success accepts a field line at the 4095 byte field-line limit" {
    __syslog_on
    local __entry __body
    printf -v __body '%*s' 4087 ''
    __body=${__body// /x}
    run _syslog "title" "$__body" "INFO" "shell"
    [ "$status" -eq 0 ]
    __entry=$(<"$BATS_TEST_TMPDIR/journal_entry")
    [[ "$__entry" == *"MESSAGE=$__body"* ]]
}

@test "_syslog Success writes an ERROR entry when the severity text is unknown" {
    __syslog_on
    local __entry
    run _syslog "title" "message" "info"
    [ "$status" -eq 0 ]
    __entry=$(<"$BATS_TEST_TMPDIR/journal_entry")
    [[ "$__entry" == *"PRIORITY=3"* ]]
}

@test "_syslog Fail when a field line is longer than 4095 bytes" {
    __syslog_on
    logger() { printf 'called\n' >> "$BATS_TEST_TMPDIR/logger_called"; return 0; }
    local __case __body
    for __case in "MESSAGE" "NOTIFICATION_TITLE"; do
        printf -v __body '%*s' 4088 ''
        __body=${__body// /x}
        if [ "$__case" = "MESSAGE" ]; then
            run _syslog "title" "$__body" "INFO" "shell"
        else
            run _syslog "$__body" "message" "INFO" "shell"
        fi
        [ "$status" -eq 10 ] || { echo "$__case => status=$status"; return 1; }
    done
    [ ! -e "$BATS_TEST_TMPDIR/logger_called" ]
}

@test "_syslog Fail when TITLE or SERVICE contains a newline" {
    __syslog_on
    local __case
    for __case in $'ti\ntle' $'ser\nvice'; do
        run _syslog "title" "message" "INFO" "$__case"
        [ "$status" -eq 10 ] || { echo "$__case => status=$status"; return 1; }
    done
}

@test "_syslog Fail and forward the logger error code" {
    __syslog_on
    logger() { cat > /dev/null; return 3; }
    run _syslog "title" "message"
    [ "$status" -eq 3 ]
}

####################################################################################################
######################################### INTERACTIVE ASK ##########################################
####################################################################################################

@test "_ask_yes_or_no returns y when user inputs y" {
  DEFAULT=false
  run _ask_yes_or_no "Do you agree?" <<< "y"
  [ "$status" -eq 0 ]
  [ "$output" = "y" ]
}

@test "_ask_string returns entered string" {
  DEFAULT=false
  run _ask_string "Enter string:" <<< "hello"
  [ "$status" -eq 0 ]
  [ "$output" = "hello" ]
}

@test "_ask_string uses default when empty input" {
  DEFAULT=false
  run _ask_string "Enter string:" "default_value" <<< ""
  [ "$status" -eq 0 ]
  [ "$output" = "default_value" ]
}

@test "_ask_yes_or_no" {
  run _ask_yes_or_no "question" "y" <<< "N"
  assert_output 'n'
}

@test "_ask_yes_or_no empty" {
  run _ask_yes_or_no "question" "y" <<< ""
  assert_output 'y'
}

@test "_ask_ip" {
  run _ask_ip "question" "127.0.0.1" <<< "127.0.0.2"
  assert_output '127.0.0.2'
}

@test "_ask_ip empty" {
  run _ask_ip "question" "127.0.0.1" <<< ""
  assert_output '127.0.0.1'
}

@test "_ask_network" {
  run _ask_network "question" "192.168.2.0/24" <<< "192.168.1.0/16"
  assert_output '192.168.1.0/16'
}

@test "_ask_network empty" {
  run _ask_network "question" "192.168.2.0/24" <<< ""
  assert_output '192.168.2.0/24'
}

@test "_ask_string" {
  run _ask_string "question" "toto" <<< "tutu"
  assert_output 'tutu'
}

@test "_ask_string empty" {
  run _ask_string "question" "toto" <<< ""
  assert_output 'toto'
}

@test "_ask_yes_or_no DEFAULT=true returns default" {
  DEFAULT=true
  run _ask_yes_or_no "question" "y"
  assert_output 'y'
}

@test "_ask_yes_or_no DEFAULT=true invalid default" {
  DEFAULT=true
  run _ask_yes_or_no "question" "z"
  [ "$status" -eq 10 ]
  [[ "$output" == *"default value is not a valid y/n"* ]]
}

@test "_ask_yes_or_no DEFAULT=true empty default" {
  DEFAULT=true
  run _ask_yes_or_no "question"
  [ "$status" -eq 10 ]
  [[ "$output" == *"default value is empty"* ]]
}

@test "_ask_yes_or_no WHIPTAIL=true yes" {
  WHIPTAIL=true
  whiptail() { return 0; }
  run _ask_yes_or_no "question"
  assert_output 'y'
}

@test "_ask_yes_or_no WHIPTAIL=true no" {
  WHIPTAIL=true
  whiptail() { return 1; }
  run _ask_yes_or_no "question"
  assert_line 'n'
  refute_line 'y'
}

@test "_ask_yes_or_no WHIPTAIL=true whiptail missing" {
  WHIPTAIL=true
  _installed() { return 1; }
  run _ask_yes_or_no "question"
  [ "$status" -eq 10 ]
  [[ "$output" == *"whiptail not found"* ]]
}

@test "_ask_yes_or_no default n case" {
  DEFAULT=false
  run _ask_yes_or_no "question" "n" <<< ""
  assert_output 'n'
}

@test "_ask_yes_or_no invalid default" {
  DEFAULT=false
  run _ask_yes_or_no "question" "z" <<< "y"
  [ "$status" -eq 10 ]
  [[ "$output" == *"default value is not valid y/n"* ]]
}

@test "_ask_yes_or_no invalid input warns then accepts" {
  DEFAULT=false
  run _ask_yes_or_no "question" <<< $'x\ny'
  assert_output --partial 'y'
}

@test "_ask_yes_or_no empty answer without default warns" {
  DEFAULT=false
  run _ask_yes_or_no "question" <<< $'\ny'
  assert_output --partial 'y'
}

@test "_ask_ip DEFAULT=true valid default" {
  DEFAULT=true
  run _ask_ip "question" "127.0.0.1"
  assert_output '127.0.0.1'
}

@test "_ask_ip DEFAULT=true invalid default" {
  DEFAULT=true
  run _ask_ip "question" "999.1.1.1"
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is not a valid ip address"* ]]
}

@test "_ask_ip DEFAULT=true empty default" {
  DEFAULT=true
  run _ask_ip "question"
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is empty"* ]]
}

@test "_ask_ip invalid input warns then accepts" {
  DEFAULT=false
  run _ask_ip "question" <<< $'notanip\n127.0.0.1'
  assert_output --partial '127.0.0.1'
}

@test "_ask_ip empty answer with invalid default" {
  DEFAULT=false
  run _ask_ip "question" "999.1.1.1" <<< ""
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is not a valid ip address"* ]]
}

@test "_ask_network DEFAULT=true valid default" {
  DEFAULT=true
  run _ask_network "question" "192.168.2.0/24"
  assert_output '192.168.2.0/24'
}

@test "_ask_network DEFAULT=true invalid default" {
  DEFAULT=true
  run _ask_network "question" "notanetwork"
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is not a valid network"* ]]
}

@test "_ask_network DEFAULT=true empty default" {
  DEFAULT=true
  run _ask_network "question"
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is empty"* ]]
}

@test "_ask_network invalid input warns then accepts" {
  DEFAULT=false
  run _ask_network "question" <<< $'badnetwork\n192.168.1.0/16'
  assert_output --partial '192.168.1.0/16'
}

@test "_ask_network empty answer with invalid default" {
  DEFAULT=false
  run _ask_network "question" "badnetwork" <<< ""
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is not a valid network"* ]]
}

@test "_ask_string DEFAULT=true returns default" {
  DEFAULT=true
  run _ask_string "question" "toto"
  assert_output 'toto'
}

@test "_ask_string DEFAULT=true empty default" {
  DEFAULT=true
  run _ask_string "question"
  [ "$status" -eq 1 ]
  [[ "$output" == *"default value is empty"* ]]
}

@test "_ask_string empty input warns then accepts" {
  DEFAULT=false
  run _ask_string "question" <<< $'\nhello'
  assert_output --partial 'hello'
}

####################################################################################################
######################################### EVERYTHING ELSE ##########################################
####################################################################################################
@test "_hello_world" {
  run $MY_GIT_DIR/shell/code/my_warp.sh -d -v --lib shell hello_world
  assert_line --index 5  'Hello world'
  assert_line --index 6 --partial 'SUCCESS'
  assert_line --index 7 --partial 'VERBOSE'
  assert_line --index 8 --partial 'INFO'
  assert_line --index 9 --partial 'WARNING'
  assert_line --index 10 --partial 'ERROR'
}

@test "_kcov" {
  run $MY_GIT_DIR/shell/code/my_warp.sh -v -d --lib shell -k --dry-run
  assert_success
}

@test "my_warp.sh => conf not found" {
  local __fake_home="$BATS_TEST_TMPDIR/home_no_conf"
  mkdir -p "$__fake_home"
  run env HOME="$__fake_home" "$MY_GIT_DIR/shell/code/my_warp.sh"
  assert_output --partial "$__fake_home/conf/my_warp.conf does not exist"
}

@test "my_warp.sh => lib_shell.sh not found" {
  local __fake_home="$BATS_TEST_TMPDIR/home_no_lib"
  mkdir -p "$__fake_home/conf" "$__fake_home/git/shell"
  echo -e "VERBOSE=false\nDEBUG=false\nMY_GIT_DIR=\"$__fake_home/git\"" > "$__fake_home/conf/my_warp.conf"
  run env HOME="$__fake_home" "$MY_GIT_DIR/shell/code/my_warp.sh"
  assert_output --partial "$__fake_home/git/shell/code/lib_shell.sh does not exist"
}

@test "my_warp.sh => dispatcher curl with options" {
  local __bindir="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$__bindir"
  printf '#!/bin/bash\necho "OK"\nexit 0\n' > "$__bindir/curl"
  chmod +x "$__bindir/curl"
  run env PATH="$__bindir:$PATH" $MY_GIT_DIR/shell/code/my_warp.sh --lib shell curl --method POST --url "http://example.com" --header "H1" --header-data "H2" --data "data"
  assert_success
  [[ "$output" == *"OK"* ]]
}

@test "my_warp.sh => dispatcher unknown command" {
  run $MY_GIT_DIR/shell/code/my_warp.sh --lib shell this_command_does_not_exist
  assert_failure
  [[ "$output" == *"command this_command_does_not_exist not found"* ]]
}

####################################################################################################
############################## BASE LIBRARY COVERAGE ###############################################
####################################################################################################

######################################## WORKING DIR ###############################################

@test "_working_dir" {
  run _working_dir
  assert_success
  assert_output "$(basename "$PWD")"
}

@test "_working_dir_count_file => no pattern" {
  run _working_dir_count_file
  assert_success
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "_working_dir_count_file => with pattern" {
  run _working_dir_count_file "*.sh"
  assert_success
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "_working_dir_count_dir => no pattern" {
  run _working_dir_count_dir
  assert_success
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "_working_dir_count_dir => with pattern" {
  run _working_dir_count_dir "bats"
  assert_success
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "_working_dir_list_dir_by_creation_date" {
  run _working_dir_list_dir_by_creation_date
  assert_success
}

######################################## RAND & UUID ###############################################

@test "_gen_rand" {
  run _gen_rand
  assert_success
  [[ "$output" =~ ^[A-Z0-9-]+$ ]]
}

@test "_gen_rand with args" {
  run _gen_rand 8 "." 12
  assert_success
  [[ "$output" =~ ^[A-Z0-9.]+$ ]]
}

@test "_gen_pin" {
  run _gen_pin
  assert_success
  [[ "$output" =~ ^[0-9]{6}$ ]]
}

@test "_gen_pin with length" {
  run _gen_pin 8
  assert_success
  [[ "$output" =~ ^[0-9]{8}$ ]]
}

@test "_gen_uuid" {
  run _gen_uuid
  assert_success
  [[ "$output" =~ ^[0-9a-fA-F-]{36}$ ]]
}

@test "_gen_uuid keeps FUNC_LIST balanced when uuidgen missing" {
  FUNC_LIST=()
  _installed() { return 1; }
  _gen_uuid >/dev/null 2>&1 || true
  [[ "${#FUNC_LIST[@]}" -eq 0 ]]
}

######################################## TIME MANAGEMENT ###########################################

@test "_date" {
  run _date
  assert_success
  [[ "$output" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]
}

@test "_timediff" {
  run _timediff "1712345678.123456789" "1712345678.223456789"
  assert_output "0s100000000"
}

@test "_timediff => borrow" {
  run _timediff "1712345678.900000000" "1712345679.100000000"
  assert_output "0s200000000"
}

@test "_timediff => leading zeros" {
  run _timediff "1712345678.001234567" "1712345678.005000000"
  assert_output "0s3765433"
}

@test "_timediff => nanosecond precision" {
  run _timediff "1.000000001" "1.000000002"
  assert_output "0s1"
}

@test "_timediff => empty start" {
  run _timediff "" "1712345678.123456789"
  assert_failure
  [[ "$output" == *"start time EMPTY"* ]]
}

@test "_timediff => empty end" {
  run _timediff "1712345678.123456789" ""
  assert_failure
  [[ "$output" == *"end time EMPTY"* ]]
}

@test "_timediff => invalid format first arg" {
  run _timediff "1.5" "2"
  assert_failure
  [[ "$output" == *"invalid timestamp"* ]]
}

@test "_timediff => invalid format second arg" {
  run _timediff "1.5" "abc"
  assert_failure
  [[ "$output" == *"invalid timestamp"* ]]
}

@test "_iso_date" {
  run _iso_date
  assert_success
  [[ "$output" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$ ]]
}

@test "_epoch_2_date" {
  run _epoch_2_date "1712345678123"
  assert_output "2024-04-05 19:34:38"
}

@test "_epoch_2_date => minimum length" {
  run _epoch_2_date "1000"
  assert_output "1970-01-01 00:00:01"
}

@test "_epoch_2_date => non-numeric" {
  run _epoch_2_date "abc"
  assert_failure
  [[ "$output" == *"epoch not numeric"* ]]
}

@test "_epoch_2_date => too short" {
  run _epoch_2_date "123"
  assert_failure
  [[ "$output" == *"epoch too short"* ]]
}

@test "_epoch_2_date => empty" {
  run _epoch_2_date ""
  assert_failure
  [[ "$output" == *"DATE EMPTY"* ]]
}

@test "_date_2_epoch" {
  run _date_2_epoch "2024-04-05 21:34:38"
  assert_success
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "_tmp_file outside a function => error" {
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_file"
  assert_failure
  [[ "$output" == *"we'r not in a function, weird"* ]]
}

@test "_tmp_file works when \$0 starts with a dash (login shell style)" {
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_file_from_dash() { _tmp_file; }; _tmp_file_from_dash" -bash
  assert_success
  [[ "$output" =~ ^/tmp/-bash/-bash_tmp_file_from_dash\. ]]
  [ -f "$output" ]
}

@test "_tmp_file creates the /tmp/<script> directory and the file" {
  local __script="eca_tmp_file_probe"
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_probe() { local __f ; __f=\"\$(_tmp_file)\" ; echo \"\$__f\" ; if [ -f \"\$__f\" ] ; then echo FILE_OK ; fi ; }; _tmp_probe" "$__script"
  assert_success
  assert_line "FILE_OK"
  [[ "${lines[0]}" =~ ^/tmp/${__script}/${__script}_tmp_probe\. ]]
  [ -d "/tmp/$__script" ]
}

@test "_tmp_file => error when \$0 does not resolve to a script name" {
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_probe() { _tmp_file; }; _tmp_probe" ""
  assert_failure
  [[ "$output" == *"SCRIPT: cannot resolve \$0"* ]]
}

@test "_tmp_file => error when the directory cannot be created" {
  local __script="eca_tmp_file_nodir"
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; mkdir() { return 1 ; } ; _tmp_probe() { _tmp_file; }; _tmp_probe" "$__script"
  assert_failure
  [[ "$output" == *"DIR: cannot create /tmp/$__script"* ]]
}

@test "_tmp_file => error when the file cannot be created" {
  local __script="eca_tmp_file_notouch"
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; touch() { return 1 ; } ; _tmp_probe() { _tmp_file; }; _tmp_probe" "$__script"
  assert_failure
  [[ "$output" == *"FILE: cannot create /tmp/$__script/"* ]]
}

@test "_tmp_dir outside a function => error" {
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_dir"
  assert_failure
  [[ "$output" == *"we'r not in a function, weird"* ]]
}

@test "_tmp_dir creates the /tmp/<script> directory and the temp directory" {
  local __script="eca_tmp_dir_probe"
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_probe() { local __d ; __d=\"\$(_tmp_dir)\" ; echo \"\$__d\" ; if [ -d \"\$__d\" ] ; then echo DIR_OK ; fi ; }; _tmp_probe" "$__script"
  assert_success
  assert_line "DIR_OK"
  [[ "${lines[0]}" =~ ^/tmp/${__script}/${__script}_tmp_probe\. ]]
  [ -d "/tmp/$__script" ]
}

@test "_tmp_dir => error when \$0 does not resolve to a script name" {
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; _tmp_probe() { _tmp_dir; }; _tmp_probe" ""
  assert_failure
  [[ "$output" == *"SCRIPT: cannot resolve \$0"* ]]
}

@test "_tmp_dir => error when the directory cannot be created" {
  local __script="eca_tmp_dir_nodir"
  run bash -c "source $MY_GIT_DIR/shell/code/lib_shell.sh; mkdir() { return 1 ; } ; _tmp_probe() { _tmp_dir; }; _tmp_probe" "$__script"
  assert_failure
  [[ "$output" == *"DIR: cannot create /tmp/$__script/"* ]]
}

######################################## JSON OBJECT BRANCHES ######################################

@test "_json_add_key_with_value with object value" {
  run _json_add_key_with_value "{}" "" "toto" '{"a":1}'
  assert_output "{
  \"toto\": {
    \"a\": 1
  }
}"
}

@test "_json_add_value_in_array with object value" {
  run _json_add_value_in_array "{}" "" "toto" '{"a":1}'
  assert_output "{
  \"toto\": [
    {
      \"a\": 1
    }
  ]
}"
}

@test "_json_add_value_in_array with object value and IFS empty" {
  IFS=''
  run _json_add_value_in_array "{}" "" "toto" '{"a":1}'
  assert_output "{
  \"toto\": [
    {
      \"a\": 1
    }
  ]
}"
}

######################################## CURL BRANCHES ############################################

@test "_curl with 2 headers" {
  curl() { echo "OK"; return 0; }
  run _curl "GET" "http://example.com" "H1" "H2"
  [ "$status" -eq 0 ]
  [[ "$output" == "OK" ]]
}

@test "_curl with 2 headers and data" {
  curl() { echo "OK"; return 0; }
  run _curl "POST" "http://example.com" "H1" "H2" "data"
  [ "$status" -eq 0 ]
  [[ "$output" == "OK" ]]
}

@test "_curl PATCH reaches curl with the PATCH method" {
  # the mock echoes its argv, so the flags _curl builds are asserted, not assumed
  curl() { echo "$*"; return 0; }
  run _curl "PATCH" "http://example.com/1" "H1" "H2" '{"state":"closed"}'
  [ "$status" -eq 0 ]
  [[ "$output" == *"-X PATCH"* ]]
  [[ "$output" == *"-H H1"* ]]
  [[ "$output" == *"-H H2"* ]]
  [[ "$output" == *'-d {"state":"closed"}'* ]]
}

@test "_curl Fail when curl returns code 3 (Wrong URL)" {
  curl() { return 3; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 3 ]
  [[ "$output" == *"Wrong URL"* ]]
}

@test "_curl Fail when curl returns code 35 (SSL)" {
  curl() { return 35; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 35 ]
  [[ "$output" == *"SSL error"* ]]
}

@test "_curl Fail when curl returns code 5 (Could not resolve proxy)" {
  curl() { return 5; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 5 ]
  [[ "$output" == *"Proxy error"* ]]
}

@test "_curl Fail when curl returns code 7 (Failed to connect to host)" {
  curl() { return 7; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 7 ]
  [[ "$output" == *"Connection error"* ]]
}

@test "_curl Fail when curl returns code 23 (Write error)" {
  curl() { return 23; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 23 ]
  [[ "$output" == *"Write error"* ]]
}

@test "_curl Fail when curl returns code 26 (Read error)" {
  curl() { return 26; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 26 ]
  [[ "$output" == *"Read error"* ]]
}

@test "_curl Fail when curl returns code 47 (Too many redirects)" {
  curl() { return 47; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 47 ]
  [[ "$output" == *"Too many redirects"* ]]
}

@test "_curl Fail when curl returns other code" {
  curl() { return 99; }
  run _curl "GET" "http://example.com"
  [ "$status" -eq 99 ]
  [[ "$output" == *"Something went wrong"* ]]
}

######################################## DECODE URL BRANCHES #######################################

@test "_decode_url with plus sign" {
  run _decode_url "a+b"
  assert_output "a b"
}

@test "_decode_url plain text" {
  run _decode_url "abc"
  assert_output "abc"
}

@test "_decode_url does not leak global j" {
  j="KEEP_ME"
  _decode_url "a%20b+c" >/dev/null
  [ "$j" == "KEEP_ME" ]
}

@test "_decode_url keeps FUNC_LIST balanced" {
  FUNC_LIST=()
  _decode_url "abc" >/dev/null 2>&1
  [[ "${#FUNC_LIST[@]}" -eq 0 ]]
  _decode_url "a%20b+c" >/dev/null 2>&1
  [[ "${#FUNC_LIST[@]}" -eq 0 ]]
}

######################################## SHELLCHECK BRANCHES #######################################

@test "_shellcheck with explicit files (no LIB)" {
  run _shellcheck "$MY_GIT_DIR/shell/code/lib_shell.sh"
  assert_success
}

@test "_shellcheck => _error must be followed by return or exit >0" {
  local f="$BATS_TEST_TMPDIR/bad_error.sh"
  printf '#!/bin/bash\n_error "some error message"\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"_error must be followed by return or exit >0"* ]]
}

@test "_shellcheck => grep is not allowed" {
  local f="$BATS_TEST_TMPDIR/raw_grep.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    echo "hello" | grep hello\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"grep is not allowed"* ]]
}

@test "_shellcheck => _func_end must have an arg" {
  local f="$BATS_TEST_TMPDIR/func_end_noarg.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    _func_end\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"_func_end must have an arg then followed by return"* ]]
}

@test "_shellcheck => _func_end must be followed by return" {
  local f="$BATS_TEST_TMPDIR/func_end_noreturn.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    _func_end "0"\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"_func_end must be followed by return"* ]]
}

@test "_shellcheck => must have an _error message if we return 1" {
  local f="$BATS_TEST_TMPDIR/func_end_noerror.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    _func_end "1" ; return 1\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must have an _error message if we return 1"* ]]
}

@test "_shellcheck => returning 0 is a bad idea" {
  local f="$BATS_TEST_TMPDIR/return_zero.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    if [ "$1" = "x" ]; then\n        return 0\n    fi\n    echo "done"\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"returning 0 is may be a bad idea"* ]]
}

@test "_shellcheck => return 0 before the last } of a function is allowed" {
  local f="$BATS_TEST_TMPDIR/return_zero_end.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    _func_start "$@"\n    echo "done"\n    _func_end "0" ; return 0\n}\n__TOP_LEVEL=1\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no error found with shellcheck"* ]]
}

@test "_shellcheck => do not use curl but _curl" {
  local f="$BATS_TEST_TMPDIR/raw_curl.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    curl http://example.com\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"do not use curl but _curl instead"* ]]
}

@test "_shellcheck => can't test docker return with a pipe" {
  local f="$BATS_TEST_TMPDIR/docker_pipe.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    docker ps | wc -l\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"can't test docker return is used with a pipe"* ]]
}

@test "_shellcheck => we must test \$? with an _error" {
  local f="$BATS_TEST_TMPDIR/dollar_question.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    ls > /dev/null\n    echo "$?"\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"we must test \$? and have _error if smth goes wrong"* ]]
}

@test "_shellcheck => something went wrong with shellcheck" {
  local f="$BATS_TEST_TMPDIR/bad_syntax.sh"
  printf '#!/bin/bash\nif then\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"something went wrong with shellcheck"* ]]
}

@test "_shellcheck => _func_end missing before return" {
  local f="$BATS_TEST_TMPDIR/func_end_missing.sh"
  printf '#!/bin/bash\n# call: _myfunc ()\n# description: test fixture.\n_myfunc() {\n    _func_start "$@"\n    _error "oops" ; return 1\n}\n' > "$f"
  run _shellcheck "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"_func_end missing before return"* ]]
}

######################################## BATS & KCOV BRANCHES ######################################

@test "_bats when bats fails" {
  LIB=shell
  bats() { return 1; }
  run _bats
  [ "$status" -eq 1 ]
  [[ "$output" == *"something went wrong with bats"* ]]
}

@test "_bats when bats not installed" {
  LIB=shell
  _installed() { return 1; }
  run _bats
  [ "$status" -eq 1 ]
  [[ "$output" == *"bats not found"* ]]
}

@test "_bats forwards the filter regex to bats --filter" {
  LIB=shell
  bats() { printf '%s\n' "$@"; return 0; }
  run _bats "^_load_lib => true$"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--filter"* ]]
  [[ "$output" == *"^_load_lib => true$"* ]]
  [[ "$output" == *"bats/tests.bats"* ]]
}

@test "_bats without filter does not pass --filter" {
  LIB=shell
  bats() { printf '%s\n' "$@"; return 0; }
  run _bats
  [ "$status" -eq 0 ]
  [[ "$output" == *"--verbose-run"* ]]
  [[ "$output" != *"--filter"* ]]
}

@test "_bats rejects more than one filter argument" {
  LIB=shell
  bats() { printf '%s\n' "$@"; return 0; }
  run _bats "alpha" "beta"
  [ "$status" -eq 10 ]
  [[ "$output" == *"too many arguments: only one filter regex is supported"* ]]
}

@test "_kcov real run with mocked kcov" {
  DRY_RUN=false
  LIB=shell
  kcov() {
    local __out=""
    for __arg in "$@"; do case "$__arg" in --*) ;; *) __out="$__arg" ; break ;; esac; done
    mkdir -p "$__out/my_warp.sh"
    printf '{"files":[{"file":"test.sh","percent_covered":"50"}]}' > "$__out/my_warp.sh/coverage.json"
    return 0
  }
  run _kcov
  assert_success
  [[ "$output" == *"test.sh 50"* ]]
}

@test "_kcov fails when jq missing" {
  LIB=shell
  _installed() { case "$1" in jq) return 1 ;; *) return 0 ;; esac; }
  run _kcov
  assert_failure
  [[ "$output" == *"jq not found"* ]]
}

@test "_kcov real run with upload and keep (AI)" {
  DRY_RUN=false
  LIB=shell
  CODECOV_TOKEN="fake-token"
  GITHUB_USERNAME="fake-user"
  kcov() {
    local __out=""
    for __arg in "$@"; do case "$__arg" in --*) ;; *) __out="$__arg" ; break ;; esac; done
    mkdir -p "$__out/my_warp.sh"
    printf '{"files":[{"file":"test.sh","percent_covered":"50"}]}' > "$__out/my_warp.sh/coverage.json"
    cat > "$__out/my_warp.sh/cobertura.xml" <<'EOF'
<coverage line-rate="0.5">
  <packages>
    <package name="shell">
      <classes>
        <class name="lib_shell.sh" filename="lib_shell.sh" line-rate="0.5">
          <lines>
            <line number="1" hits="0"/>
          </lines>
        </class>
      </classes>
    </package>
  </packages>
</coverage>
EOF
    return 0
  }
  codecov() { return 0; }
  run _kcov AI
  assert_success
  [[ "$output" == *"kcov report kept at:"* ]]
  [[ "$output" == *"uncovered lines: lib_shell.sh:1"* ]]
}

@test "_kcov_resume => outputs uncovered lines per file" {
  local __dir="$BATS_TEST_TMPDIR/resume"
  mkdir -p "$__dir"
  cat > "$__dir/cobertura.xml" <<'EOF'
<coverage line-rate="0.5">
  <packages>
    <package name="shell">
      <classes>
        <class name="lib_shell.sh" filename="lib_shell.sh" line-rate="0.5">
          <lines>
            <line number="156" hits="1"/>
            <line number="191" hits="0"/>
            <line number="206" hits="0"/>
            <line number="222" hits="1"/>
          </lines>
        </class>
        <class name="my_warp.sh" filename="my_warp.sh" line-rate="1.0">
          <lines>
            <line number="1" hits="1"/>
            <line number="2" hits="1"/>
          </lines>
        </class>
      </classes>
    </package>
  </packages>
</coverage>
EOF
  run _kcov_resume "$__dir"
  assert_success
  [[ "$output" == *"lib_shell.sh:191,206"* ]]
  [[ "$output" == *"my_warp.sh:"* ]]
}

@test "_kcov_resume => discovers files from the report (e.g. lib_tempo_shell.sh)" {
  local __dir="$BATS_TEST_TMPDIR/resume_tempo"
  mkdir -p "$__dir"
  cat > "$__dir/cobertura.xml" <<'EOF'
<coverage line-rate="0.5">
  <packages>
    <package name="tempo_shell">
      <classes>
        <class name="lib_tempo_shell.sh" filename="lib_tempo_shell.sh" line-rate="0.5">
          <lines>
            <line number="10" hits="0"/>
            <line number="11" hits="1"/>
          </lines>
        </class>
      </classes>
    </package>
  </packages>
</coverage>
EOF
  run _kcov_resume "$__dir"
  assert_success
  [[ "$output" == *"lib_tempo_shell.sh:10"* ]]
}

@test "_kcov_resume => empty lists when all lines covered" {
  local __dir="$BATS_TEST_TMPDIR/resume_ok"
  mkdir -p "$__dir"
  cat > "$__dir/cobertura.xml" <<'EOF'
<coverage line-rate="1.0">
  <packages>
    <package name="shell">
      <classes>
        <class name="lib_shell.sh" filename="lib_shell.sh" line-rate="1.0">
          <lines>
            <line number="156" hits="1"/>
            <line number="191" hits="1"/>
          </lines>
        </class>
        <class name="my_warp.sh" filename="my_warp.sh" line-rate="1.0">
          <lines>
            <line number="1" hits="1"/>
          </lines>
        </class>
      </classes>
    </package>
  </packages>
</coverage>
EOF
  run _kcov_resume "$__dir"
  assert_success
  [[ "$output" == *"lib_shell.sh:"* ]]
  [[ "$output" == *"my_warp.sh:"* ]]
}

@test "_kcov_resume => cobertura.xml not found" {
  local __dir="$BATS_TEST_TMPDIR/resume_missing"
  mkdir -p "$__dir"
  run _kcov_resume "$__dir"
  [ "$status" -eq 1 ]
  [[ "$output" == *"cobertura.xml not found"* ]]
}

@test "_kcov_resume => dir empty" {
  run _kcov_resume
  [ "$status" -eq 10 ]
  [[ "$output" == *"DIR EMPTY"* ]]
}

@test "_kcov_resume => dir does not exist" {
  run _kcov_resume "$BATS_TEST_TMPDIR/does_not_exist"
  [ "$status" -eq 10 ]
  [[ "$output" == *"DIR NOT FOUND"* ]]
}

############################################### DOC #################################################

@test "_doc => missing filename argument" {
  run _doc
  [ "$status" -eq 10 ]
  [[ "$output" == *"FILENAME EMPTY"* ]]
}

@test "_doc => LIB empty" {
  LIB=""
  run _doc "$BATS_TEST_TMPDIR/doc.md"
  [ "$status" -eq 10 ]
  [[ "$output" == *"LIB EMPTY"* ]]
}

@test "_doc => lib file not found" {
  LIB="fake_does_not_exist"
  run _doc "$BATS_TEST_TMPDIR/doc.md"
  [ "$status" -eq 10 ]
  [[ "$output" == *"LIB FILE NOT FOUND"* ]]
}

@test "_doc => documented mode regenerates functions.md (shell)" {
  local __out="$BATS_TEST_TMPDIR/functions_doc.md"
  LIB=shell
  run _doc "$__out"
  assert_success
  diff "$MY_GIT_DIR/shell/code/functions.md" "$__out"
  assert_success
}

@test "_doc => generic mode documents a lib without markers" {
  local __fakeroot="$BATS_TEST_TMPDIR/fakelibs"
  mkdir -p "$__fakeroot/generic"
  cat > "$__fakeroot/generic/lib_generic.sh" <<'EOF'
# call: _generic_echo ($1:msg)
# description: Echoes a message.
_generic_echo () {
    echo "$1"
}
EOF
  MY_GIT_DIR="$__fakeroot"
  LIB="generic"
  local __out="$BATS_TEST_TMPDIR/generic.md"
  run _doc "$__out"
  assert_success
  $GREP -q "### \`_generic_echo\`" "$__out"
  assert_success
  $GREP -q "1. \*\*Description:\*\* Echoes a message." "$__out"
  assert_success
}

####################################################################################################
############################################### CRYPT ##############################################
####################################################################################################

# installs a fake `gpg` recording its argv and creating the file given after `--output`
__crypt_gpg_stub() {
  local __dir="$BATS_TEST_TMPDIR/gpgstub"

  mkdir -p "$__dir"
  cat > "$__dir/gpg" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "$GPG_STUB_LOG"
out=""
prev=""
for __a in "$@"; do
    if [ "$prev" == "--output" ]; then out="$__a" ; fi
    prev="$__a"
done
if [ -n "$out" ]; then : > "$out" ; fi
exit "${GPG_STUB_EXIT:-0}"
STUB
  chmod +x "$__dir/gpg"
  # the stub runs as a child process: its log path and exit override must be exported
  GPG_STUB_LOG="$BATS_TEST_TMPDIR/gpg.log"
  export GPG_STUB_LOG
  GPG_STUB_EXIT=0
  export GPG_STUB_EXIT
  : > "$GPG_STUB_LOG"
  GPG="$__dir/gpg"
}

# points GnuPG at a throwaway keyring under $BATS_TEST_TMPDIR, so the tests never touch the
# developer's own keyring or agent
__crypt_gnupghome() {
  GNUPGHOME="$BATS_TEST_TMPDIR/gnupg"
  # GNUPGHOME must be exported: the test keyring has to be used by the gpg child processes too,
  # never the developer's real keyring
  export GNUPGHOME
  mkdir -p "$GNUPGHOME"
  chmod 700 "$GNUPGHOME"
}

# creates a throwaway keyring (passphrase-less key) and encrypts $1 into $2 with it, so the
# decrypt tests stay non-interactive
__crypt_fixture() {
  local __plain="$1"
  local __enc="$2"

  __crypt_gnupghome
  gpg --batch --quiet --passphrase '' --quick-generate-key 'shell test <test@example.invalid>' default default 0
  gpg --batch --quiet --yes --trust-model always --default-recipient-self --output "$__enc" --encrypt "$__plain"
}

@test "_gpg_bin => returns the configured binary" {
  command -v gpg >/dev/null 2>&1 || skip "gpg is not installed"
  GPG="$(command -v gpg)"
  run _gpg_bin
  assert_success
  assert_output "$GPG"
}

@test "_gpg_bin => fails when the binary is missing" {
  GPG="$BATS_TEST_TMPDIR/nope/gpg"
  run _gpg_bin
  [ "$status" -eq 10 ]
  [[ "$output" == *"no usable"* ]]
}

@test "_gpg_encrypt => encrypts symmetrically with a terminal passphrase" {
  __crypt_gpg_stub
  printf 'x = "1"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/out.gpg"
  assert_success
  [ -f "$BATS_TEST_TMPDIR/out.gpg" ]
  [ "$(stat -c '%a' "$BATS_TEST_TMPDIR/out.gpg")" == "600" ]
  run cat "$GPG_STUB_LOG"
  [[ "$output" == *"--symmetric"* ]]
  [[ "$output" == *"--cipher-algo AES256"* ]]
  [[ "$output" == *"--pinentry-mode loopback"* ]]
  [[ "$output" != *"--batch"* ]]
  [[ "$output" != *"--recipient"* ]]
}

@test "_gpg_encrypt => fails when gpg fails" {
  __crypt_gpg_stub
  GPG_STUB_EXIT=2
  printf 'x = "1"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/out.gpg"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not encrypt"* ]]
}

@test "_gpg_encrypt => fails when gpg fails with a given passphrase" {
  __crypt_gpg_stub
  GPG_STUB_EXIT=2
  printf 'x = "1"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/out.gpg" "S3cret-H0rse"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not encrypt"* ]]
}

@test "_gpg_encrypt => rejects a missing source file" {
  run _gpg_encrypt "$BATS_TEST_TMPDIR/missing.txt" "$BATS_TEST_TMPDIR/out.gpg"
  [ "$status" -eq 10 ]
  [[ "$output" == *"not found"* ]]
}

@test "_gpg_encrypt => hands the third-argument passphrase to gpg on stdin only" {
  __crypt_gpg_stub
  printf 'x = "1"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/out.gpg" "S3cret-H0rse"
  assert_success
  [ -f "$BATS_TEST_TMPDIR/out.gpg" ]
  [ "$(stat -c '%a' "$BATS_TEST_TMPDIR/out.gpg")" == "600" ]
  run cat "$GPG_STUB_LOG"
  [[ "$output" == *"--symmetric"* ]]
  [[ "$output" == *"--cipher-algo AES256"* ]]
  [[ "$output" == *"--pinentry-mode loopback"* ]]
  [[ "$output" == *"--batch"* ]]
  [[ "$output" == *"--passphrase-fd 0"* ]]
  [[ "$output" != *"S3cret-H0rse"* ]]
}

@test "_gpg_decrypt => decrypts through gpg with a terminal passphrase" {
  __crypt_gpg_stub
  : > "$BATS_TEST_TMPDIR/enc.gpg"
  run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/dest.tfvars"
  assert_success
  run cat "$GPG_STUB_LOG"
  [[ "$output" == *"--decrypt $BATS_TEST_TMPDIR/enc.gpg"* ]]
  [[ "$output" == *"--pinentry-mode loopback"* ]]
  [[ "$output" != *"--batch"* ]]
}

@test "_gpg_decrypt => hands the third-argument passphrase to gpg on stdin only" {
  __crypt_gpg_stub
  : > "$BATS_TEST_TMPDIR/enc.gpg"
  run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/dest.tfvars" "S3cret-H0rse"
  assert_success
  run cat "$GPG_STUB_LOG"
  [[ "$output" == *"--decrypt $BATS_TEST_TMPDIR/enc.gpg"* ]]
  [[ "$output" == *"--pinentry-mode loopback"* ]]
  [[ "$output" == *"--batch"* ]]
  [[ "$output" == *"--passphrase-fd 0"* ]]
  [[ "$output" != *"S3cret-H0rse"* ]]
}

@test "_gpg_decrypt => fails when gpg fails with a given passphrase" {
  __crypt_gpg_stub
  GPG_STUB_EXIT=2
  : > "$BATS_TEST_TMPDIR/enc.gpg"
  run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/dest.tfvars" "S3cret-H0rse"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not decrypt"* ]]
}

@test "_gpg_decrypt => decrypts a real file with mode 600" {
  command -v gpg >/dev/null 2>&1 || skip "gpg is not installed"
  printf 'x = "secret-value"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  __crypt_fixture "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/enc.gpg"
  GPG="$(command -v gpg)"
  run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/dec.txt"
  assert_success
  [ "$(stat -c '%a' "$BATS_TEST_TMPDIR/dec.txt")" == "600" ]
  run diff "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/dec.txt"
  assert_success
}

@test "_gpg_decrypt => fails closed on a corrupt file" {
  command -v gpg >/dev/null 2>&1 || skip "gpg is not installed"
  GPG="$(command -v gpg)"
  printf 'not an openpgp message\n' > "$BATS_TEST_TMPDIR/broken.gpg"
  run _gpg_decrypt "$BATS_TEST_TMPDIR/broken.gpg" "$BATS_TEST_TMPDIR/out.tfvars"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not decrypt"* ]]
}

@test "_gpg_decrypt => rejects a missing source file" {
  run _gpg_decrypt "$BATS_TEST_TMPDIR/missing.gpg" "$BATS_TEST_TMPDIR/out.tfvars"
  [ "$status" -eq 10 ]
  [[ "$output" == *"not found"* ]]
}

# the passphrase of the third argument is really the one gpg uses: encrypt and decrypt with
# it through the real binary, on a throwaway keyring, without any interactive prompt
@test "_gpg_encrypt/_gpg_decrypt => round-trip with the passphrase of the third argument" {
  command -v gpg >/dev/null 2>&1 || skip "gpg is not installed"
  __crypt_gnupghome
  GPG="$(command -v gpg)"
  printf 'x = "secret-value"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/enc.gpg" "S3cret-H0rse"
  assert_success
  [ "$(stat -c '%a' "$BATS_TEST_TMPDIR/enc.gpg")" == "600" ]
  run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/dec.txt" "S3cret-H0rse"
  assert_success
  [ "$(stat -c '%a' "$BATS_TEST_TMPDIR/dec.txt")" == "600" ]
  run diff "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/dec.txt"
  assert_success
}

# the passphrase travels on stdin through a pipeline and is handed to printf as a single
# argument: a value holding spaces, quotes, `$`, `%` or backslashes must survive unchanged
@test "_gpg_encrypt/_gpg_decrypt => round-trip with passphrases holding spaces and metacharacters" {
  command -v gpg >/dev/null 2>&1 || skip "gpg is not installed"
  __crypt_gnupghome
  GPG="$(command -v gpg)"
  printf 'x = "secret-value"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  local __pass
  for __pass in 'pa ss;wo"rd$1\2 %s x' '  leading and trailing  ' 'quo"te $(cmd) ${var} `printf x`'; do
    run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/enc.gpg" "$__pass"
    assert_success
    run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/dec.txt" "$__pass"
    assert_success
    run diff "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/dec.txt"
    assert_success
  done
}

@test "_gpg_decrypt => fails closed on a wrong third-argument passphrase" {
  command -v gpg >/dev/null 2>&1 || skip "gpg is not installed"
  __crypt_gnupghome
  GPG="$(command -v gpg)"
  printf 'x = "secret-value"\n' > "$BATS_TEST_TMPDIR/plain.txt"
  run _gpg_encrypt "$BATS_TEST_TMPDIR/plain.txt" "$BATS_TEST_TMPDIR/enc.gpg" "S3cret-H0rse"
  assert_success
  run _gpg_decrypt "$BATS_TEST_TMPDIR/enc.gpg" "$BATS_TEST_TMPDIR/out.tfvars" "Wr0ng-H0rse"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not decrypt"* ]]
  # whatever gpg left behind (absent or empty), it must not hold the plaintext
  run $GREP -q "secret-value" "$BATS_TEST_TMPDIR/out.tfvars"
  [ "$status" -ne 0 ]
}

####################################################################################################
########################################### TUI HELPERS ############################################
####################################################################################################

@test "_tui_whiptail runs whiptail with TERM=ansi by default and leaves the caller's TERM alone" {
  whiptail() { printf 'term=%s args=%s\n' "$TERM" "$*"; return 0; }
  unset TUI_TERM
  TERM="xterm-256color"
  run _tui_whiptail --title "Info" --msgbox "Done" 12 78
  assert_success
  assert_output --partial "term=ansi args=--title Info --msgbox Done 12 78"
  [ "$TERM" = "xterm-256color" ]
}

@test "_tui_whiptail takes the terminal type from TUI_TERM" {
  whiptail() { printf 'term=%s\n' "$TERM"; return 0; }
  TUI_TERM="linux"
  run _tui_whiptail --msgbox "Done" 12 78
  assert_success
  assert_output --partial "term=linux"
}

@test "_tui_whiptail prints the answer whiptail writes on stderr" {
  whiptail() { printf 'B\n' >&2; return 0; }
  __answer=$(_tui_whiptail --menu "Choose:" 15 60 2 "A" "Network" "B" "Disk" 2>/dev/null)
  [ "$__answer" = "B" ]
}

@test "_tui_whiptail forwards the exit code of whiptail" {
  whiptail() { return 255; }
  run _tui_whiptail --yesno "Sure ?" 10 60
  [ "$status" -eq 255 ]
  assert_output --partial "WHIPTAIL"
}

@test "_tui_whiptail without argument" {
  run _tui_whiptail
  [ "$status" -eq 10 ]
  assert_output --partial "ARGUMENTS"
}

@test "_tui_whiptail invalid TUI_TERM" {
  TUI_TERM="bad term;"
  run _tui_whiptail --msgbox "Done" 12 78
  [ "$status" -eq 10 ]
  assert_output --partial "TUI_TERM"
}

@test "_tui_whiptail whiptail missing" {
  _installed() { return 1; }
  run _tui_whiptail --msgbox "Done" 12 78
  [ "$status" -eq 10 ]
  assert_output --partial "whiptail not found"
}

@test "_tui_can_display no terminal" {
  run _tui_can_display
  assert_failure
}

@test "_tui_can_display whiptail missing" {
  _installed() { return 1; }
  run _tui_can_display
  assert_failure
}

@test "_tui_textbox prints the file without a terminal" {
  printf 'first line\nsecond line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_textbox "Missing prerequisite" "$BATS_TEST_TMPDIR/report"
  assert_success
  assert_output --partial "Missing prerequisite"
  assert_output --partial "second line"
}

@test "_tui_textbox prints a last line that has no newline" {
  printf 'first line\nsecond line' > "$BATS_TEST_TMPDIR/report"
  run _tui_textbox "Report" "$BATS_TEST_TMPDIR/report"
  assert_success
  assert_output --partial "second line"
}

@test "_tui_textbox empty title" {
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_textbox "" "$BATS_TEST_TMPDIR/report"
  [ "$status" -eq 10 ]
  [[ "$output" == *"TITLE: empty"* ]]
}

@test "_tui_textbox missing file" {
  run _tui_textbox "title" "$BATS_TEST_TMPDIR/no-such-file"
  [ "$status" -eq 10 ]
  [[ "$output" == *"does not exist"* ]]
}

@test "_tui_message prints the text without a terminal" {
  run _tui_message "Prerequisites OK" "Everything is in place."
  assert_success
  assert_output --partial "Prerequisites OK"
  assert_output --partial "Everything is in place."
}

@test "_tui_message empty text" {
  run _tui_message "title" ""
  [ "$status" -eq 10 ]
  [[ "$output" == *"TEXT: empty"* ]]
}

@test "_tui_gauge logs the frames without a terminal" {
  run _tui_gauge "linux_ha" "Checking ..." <<< $'25\nXXX\nChecking whiptail ...\nXXX\n100\nXXX\nDone\nXXX\n'
  assert_success
  assert_output --partial "Checking whiptail ..."
  assert_output --partial "Done"
  refute_output --partial "XXX"
}

@test "_tui_gauge draws the gauge when a terminal is available" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; cat > /dev/null; return 0; }
  run _tui_gauge "linux_ha" "Checking ..." <<< $'50\n'
  assert_success
  assert_output --partial "--gauge"
}

@test "_tui_gauge empty title" {
  run _tui_gauge "" "text"
  [ "$status" -eq 10 ]
  [[ "$output" == *"TITLE: empty"* ]]
}

@test "_tui_gauge empty text" {
  run _tui_gauge "title" ""
  [ "$status" -eq 10 ]
  [[ "$output" == *"TEXT: empty"* ]]
}

@test "_tui_can_ask no terminal" {
  run _tui_can_ask
  assert_failure
}

@test "_tui_can_ask whiptail missing" {
  _installed() { return 1; }
  run _tui_can_ask
  assert_failure
}

@test "_tui_gauge_frames turns every task into a frame and keeps the log" {
  printf 'PLAY [cluster]\nTASK [Install HA packages] ****\nok: [cl1n1]\nTASK [Start the cluster] ****\nchanged: [cl1n1]\n' > "$BATS_TEST_TMPDIR/output"

  run _tui_gauge_frames "$BATS_TEST_TMPDIR/play.log" "4" < "$BATS_TEST_TMPDIR/output"
  assert_success
  assert_output --partial "Starting"
  assert_output --partial "Install HA packages"
  assert_output --partial "Start the cluster"
  assert_output --partial "Done"
  refute_output --partial "ok: [cl1n1]"
  run cat "$BATS_TEST_TMPDIR/play.log"
  assert_output --partial "ok: [cl1n1]"
  assert_output --partial "changed: [cl1n1]"
}

@test "_tui_gauge_frames writes the XXX percentage message XXX order" {
  printf 'TASK [Install HA packages] ****\n' > "$BATS_TEST_TMPDIR/output"

  run _tui_gauge_frames "$BATS_TEST_TMPDIR/play.log" "2" < "$BATS_TEST_TMPDIR/output"
  assert_success
  assert_line --index 0 "XXX"
  assert_line --index 1 "0"
  assert_line --index 2 "Starting"
  assert_line --index 3 "XXX"
  assert_line --index 4 "XXX"
  assert_line --index 5 "50"
  assert_line --index 6 "Install HA packages"
  assert_line --index 7 "XXX"
  assert_line --index 8 "XXX"
  assert_line --index 9 "100"
  assert_line --index 10 "Done"
  assert_line --index 11 "XXX"
}

@test "_tui_gauge_frames keeps a last task without a newline" {
  printf 'TASK [first] ****\nTASK [last] ****' > "$BATS_TEST_TMPDIR/output"

  run _tui_gauge_frames "$BATS_TEST_TMPDIR/play.log" "2" < "$BATS_TEST_TMPDIR/output"
  assert_success
  assert_output --partial "first"
  assert_output --partial "last"
  run cat "$BATS_TEST_TMPDIR/play.log"
  assert_output --partial "TASK [last]"
}

@test "_tui_gauge_frames refuses a total that is not a number" {
  run _tui_gauge_frames "$BATS_TEST_TMPDIR/play.log" "many" < /dev/null
  [ "$status" -eq 10 ]
  [[ "$output" == *"TOTAL"* ]]
}

@test "_tui_failure_box shows the command, the log path and the tail" {
  printf 'one\ntwo\nFATAL\n' > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { cp "$2" "$BATS_TEST_TMPDIR/box" ; printf '%s\n' "$3" > "$BATS_TEST_TMPDIR/height" ; return 0 ; }

  run _tui_failure_box "Run failed" "do-it --now" "$BATS_TEST_TMPDIR/run.log" "7"
  assert_success
  run cat "$BATS_TEST_TMPDIR/box"
  assert_output --partial "exit code 7, run it again with:"
  assert_output --partial "do-it --now"
  assert_output --partial "$BATS_TEST_TMPDIR/run.log"
  assert_output --partial "(3 lines)"
  assert_output --partial "FATAL"
  [ -f "$BATS_TEST_TMPDIR/run.log" ]
}

@test "_tui_failure_box opens a box tall enough for its content" {
  printf 'line %s\n' $(seq 1 40) > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { cp "$2" "$BATS_TEST_TMPDIR/box" ; printf '%s\n' "$3" > "$BATS_TEST_TMPDIR/height" ; return 0 ; }
  tput() { printf '24\n' ; }

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/height"
  # 2 header lines and the tail of 15, plus the 3 rows whiptail keeps for its border and buttons
  assert_output "20"
}

@test "_tui_failure_box never opens taller than the terminal" {
  printf 'line %s\n' $(seq 1 40) > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { printf '%s\n' "$3" > "$BATS_TEST_TMPDIR/height" ; return 0 ; }
  tput() { printf '14\n' ; }

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/height"
  assert_output "12"
}

@test "_tui_failure_box keeps a small but valid terminal height" {
  printf 'line %s\n' $(seq 1 40) > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { printf '%s\n' "$3" > "$BATS_TEST_TMPDIR/height" ; return 0 ; }
  tput() { printf '11\n' ; }

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/height"
  assert_output "10"
}

@test "_tui_failure_box counts a log whose last line has no newline" {
  printf 'one\ntwo\nFATAL' > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { cp "$2" "$BATS_TEST_TMPDIR/box" ; return 0 ; }

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/box"
  assert_output --partial "(3 lines)"
  assert_output --partial "FATAL"
}

@test "_tui_failure_box keeps only the last lines of a long log" {
  printf 'line %s\n' $(seq 1 40) > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { cp "$2" "$BATS_TEST_TMPDIR/box" ; return 0 ; }

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/box"
  assert_output --partial "(40 lines)"
  assert_output --partial "line 40"
  refute_output --partial "line 20"
}

@test "_tui_failure_box honours TUI_PLAY_TAIL" {
  printf 'aaa\nbbb\nccc\nddd\n' > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { cp "$2" "$BATS_TEST_TMPDIR/box" ; return 0 ; }
  TUI_PLAY_TAIL=2

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/box"
  assert_output --partial "its last 2 lines"
  assert_output --partial "ddd"
  refute_output --partial "aaa"
}

@test "_tui_failure_box says so when the log is empty" {
  : > "$BATS_TEST_TMPDIR/run.log"
  _tui_textbox() { cp "$2" "$BATS_TEST_TMPDIR/box" ; return 0 ; }

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "1"
  assert_success
  run cat "$BATS_TEST_TMPDIR/box"
  assert_output --partial "(0 lines)"
  assert_output --partial "it printed nothing."
}

@test "_tui_failure_box rejects an empty command" {
  printf 'x\n' > "$BATS_TEST_TMPDIR/run.log"

  run _tui_failure_box "Run failed" "" "$BATS_TEST_TMPDIR/run.log" "1"
  [ "$status" -eq 10 ]
  [[ "$output" == *"COMMAND"* ]]
}

@test "_tui_failure_box rejects a log that does not exist" {
  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/no-such.log" "1"
  [ "$status" -eq 10 ]
  [[ "$output" == *"does not exist"* ]]
}

@test "_tui_failure_box rejects a code that is not a number" {
  printf 'x\n' > "$BATS_TEST_TMPDIR/run.log"

  run _tui_failure_box "Run failed" "do-it" "$BATS_TEST_TMPDIR/run.log" "many"
  [ "$status" -eq 10 ]
  [[ "$output" == *"CODE"* ]]
}

@test "_tui_gauge_playbook rejects an empty playbook" {
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"

  run _tui_gauge_playbook "" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml"
  [ "$status" -eq 10 ]
  [[ "$output" == *"PLAYBOOK"* ]]
}

@test "_tui_gauge_playbook rejects a missing directory" {
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR/no-such-dir" "$BATS_TEST_TMPDIR/inventory.yaml"
  [ "$status" -eq 10 ]
  [[ "$output" == *"DIRECTORY"* ]]
}

@test "_tui_gauge_playbook rejects a missing ansible-playbook" {
  _installed() { return 1; }
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml"
  [ "$status" -eq 10 ]
  [[ "$output" == *"ansible-playbook not found"* ]]
}

@test "_tui_gauge_playbook reports a temp file it cannot create" {
  _installed() { return 0; }
  _tmp_file() { return 1; }
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"
  ansible-playbook() { printf '    tasks:\n      one\n' ; return 0; }

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"TMP"* ]]
}

@test "_tui_gauge_frames follows the tasks seen" {
  printf 'TASK [first] ****\nTASK [second] ****\n' > "$BATS_TEST_TMPDIR/output"

  run _tui_gauge_frames "$BATS_TEST_TMPDIR/play.log" "4" < "$BATS_TEST_TMPDIR/output"
  assert_success
  assert_output --partial "25"
  assert_output --partial "50"
  assert_output --partial "100"
}

@test "_tui_gauge_frames empty log path" {
  run _tui_gauge_frames "" "4" < /dev/null
  [ "$status" -eq 10 ]
  [[ "$output" == *"LOG"* ]]
}

@test "_tui_gauge_playbook runs a successful play" {
  _installed() { return 0; }
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"
  ansible-playbook() {
    case "$*" in
      *--list-tasks* ) printf '    tasks:\n      one\n      two\n' ;;
      * ) printf 'PLAY [cluster]\nTASK [one] ****\nok: [cl1n1]\n' ;;
    esac
    return 0
  }

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml"
  assert_success
}

@test "_tui_gauge_playbook shows the command and keeps the log of a failure" {
  _installed() { return 0; }
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"
  ansible-playbook() {
    case "$*" in
      *--list-tasks* ) printf '    tasks:\n      one\n' ;;
      * ) printf 'TASK [one] ****\nfatal: [cl1n1]: FAILED! => boom\n' ; return 2 ;;
    esac
    return 0
  }
  _tmp_file() {
    if [ ! -e "$BATS_TEST_TMPDIR/play.log" ] ; then printf '%s\n' "$BATS_TEST_TMPDIR/play.log" ; touch "$BATS_TEST_TMPDIR/play.log"
    else printf '%s\n' "$BATS_TEST_TMPDIR/detail" ; touch "$BATS_TEST_TMPDIR/detail" ; fi
  }
  _tui_textbox() { printf '%s\n' "$1" > "$BATS_TEST_TMPDIR/textbox.log" ; cat "$2" >> "$BATS_TEST_TMPDIR/textbox.log" ; return 0; }

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml" --tags deploy
  [ "$status" -eq 2 ]
  run cat "$BATS_TEST_TMPDIR/textbox.log"
  assert_output --partial "Playbook failed"
  assert_output --partial "exit code 2"
  assert_output --partial "ansible-playbook -i $BATS_TEST_TMPDIR/inventory.yaml --tags deploy play.yaml"
  assert_output --partial "$BATS_TEST_TMPDIR/play.log"
  assert_output --partial "FAILED! => boom"
  [ -f "$BATS_TEST_TMPDIR/play.log" ]
}

@test "_tui_gauge_playbook removes the log of a success" {
  _installed() { return 0; }
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"
  ansible-playbook() {
    case "$*" in
      *--list-tasks* ) printf '    tasks:\n      one\n' ;;
      * ) printf 'TASK [one] ****\nok: [cl1n1]\n' ;;
    esac
    return 0
  }
  _tmp_file() { printf '%s\n' "$BATS_TEST_TMPDIR/play.log" ; touch "$BATS_TEST_TMPDIR/play.log" ; }

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml"
  assert_success
  [ ! -f "$BATS_TEST_TMPDIR/play.log" ]
}

@test "_tui_gauge_playbook rejects an empty extra argument" {
  _installed() { return 0; }
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml" "" 
  [ "$status" -eq 10 ]
  [[ "$output" == *"ARGUMENT"* ]]
}

@test "_tui_gauge_playbook missing playbook" {
  printf 'all:\n' > "$BATS_TEST_TMPDIR/inventory.yaml"

  run _tui_gauge_playbook "no-such-play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/inventory.yaml"
  [ "$status" -eq 10 ]
  [[ "$output" == *"PLAYBOOK"* ]]
}

@test "_tui_gauge_playbook missing inventory" {
  printf -- '---\n- hosts: all\n' > "$BATS_TEST_TMPDIR/play.yaml"

  run _tui_gauge_playbook "play.yaml" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/no-such-inventory.yaml"
  [ "$status" -eq 10 ]
  [[ "$output" == *"INVENTORY"* ]]
}

@test "_tui_ok_cancel_box logs the file and cannot ask without a terminal" {
  printf 'a line\nlast line without newline' > "$BATS_TEST_TMPDIR/report"
  run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report"
  [ "$status" -eq 3 ]
  assert_output --partial "Report"
  assert_output --partial "last line without newline"
}

@test "_tui_ok_cancel_box answers OK when the user presses OK" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report" < /dev/null
  assert_success
  assert_output --partial "--yesno"
  assert_output --partial "--yes-button OK"
  assert_output --partial "--no-button CANCEL"
  assert_output --partial "20 78"
}

@test "_tui_ok_cancel_box widens the box for a long line" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  printf '%*s\n' 100 '' | tr ' ' 'x' > "$BATS_TEST_TMPDIR/report"
  COLUMNS=120 run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report" < /dev/null
  assert_success
  assert_output --partial "20 106"
}

@test "_tui_ok_cancel_box reads the terminal width when COLUMNS is unset" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  tput() { printf '120\n' ; return 0; }
  printf '%*s\n' 100 '' | tr ' ' 'x' > "$BATS_TEST_TMPDIR/report"
  unset COLUMNS

  run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report" < /dev/null
  assert_success
  assert_output --partial "20 106"
}

@test "_tui_ok_cancel_box never widens past the terminal" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  printf '%*s\n' 200 '' | tr ' ' 'x' > "$BATS_TEST_TMPDIR/report"
  COLUMNS=84 run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report" < /dev/null
  assert_success
  assert_output --partial "20 84"
  refute_output --partial "20 206"
}

@test "_tui_ok_cancel_box falls back to 80 columns" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  tput() { return 1; }
  printf '%*s\n' 200 '' | tr ' ' 'x' > "$BATS_TEST_TMPDIR/report"
  COLUMNS=0 run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report" < /dev/null
  assert_success
  assert_output --partial "20 80"
}

@test "_tui_ok_cancel_box takes the labels of its buttons" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_ok_cancel_box "Question ?" "$BATS_TEST_TMPDIR/report" "Yes" "No" < /dev/null
  assert_success
  assert_output --partial "--yes-button Yes"
  assert_output --partial "--no-button No"
}

@test "_tui_ok_cancel_box empty button label" {
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_ok_cancel_box "title" "$BATS_TEST_TMPDIR/report" "" "No"
  [ "$status" -eq 10 ]
  [[ "$output" == *"OK LABEL"* ]]
}

@test "_tui_menu prints the chosen tag" {
  _tui_can_ask() { return 0; }
  whiptail() { printf 'B\n' >&2; return 0; }
  run _tui_menu "Main" "Choose:" 15 60 3 "A" "Network" "B" "Disk"
  assert_success
  assert_output "B"
}

@test "_tui_menu answers 1 when cancelled" {
  _tui_can_ask() { return 0; }
  whiptail() { return 1; }
  run _tui_menu "Main" "Choose:" 15 60 3 "A" "Network" "B" "Disk"
  [ "$status" -eq 1 ]
}

@test "_tui_menu empty title" {
  run _tui_menu "" "Choose:" 15 60 3 "A" "Network"
  [ "$status" -eq 10 ]
  [[ "$output" == *"TITLE: empty"* ]]
}

@test "_tui_menu a size that is not a number" {
  run _tui_menu "Main" "Choose:" "big" 60 3 "A" "Network"
  [ "$status" -eq 10 ]
  [[ "$output" == *"SIZE"* ]]
}

@test "_tui_menu without a complete entry" {
  run _tui_menu "Main" "Choose:" 15 60 3 "A"
  [ "$status" -eq 10 ]
  [[ "$output" == *"ENTRIES"* ]]
}

@test "_tui_menu cannot ask without a terminal" {
  run _tui_menu "Main" "Choose:" 15 60 3 "A" "Network"
  [ "$status" -eq 1 ]
  [[ "$output" == *"cannot be asked"* ]]
}

@test "_tui_yes_no_box asks with a Yes and a No button" {
  _tui_can_display() { return 0; }
  whiptail() { printf '%s\n' "$*"; return 0; }
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_yes_no_box "Question ?" "$BATS_TEST_TMPDIR/report" < /dev/null
  assert_success
  assert_output --partial "--yes-button Yes"
  assert_output --partial "--no-button No"
}

@test "_tui_yes_no_box answers 1 when the user presses No" {
  _tui_can_display() { return 0; }
  whiptail() { return 1; }
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_yes_no_box "Question ?" "$BATS_TEST_TMPDIR/report" < /dev/null
  [ "$status" -eq 1 ]
}

@test "_tui_yes_no_box empty title" {
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_yes_no_box "" "$BATS_TEST_TMPDIR/report"
  [ "$status" -eq 10 ]
  [[ "$output" == *"TITLE: empty"* ]]
}

@test "_tui_ok_cancel_box answers CANCEL when the user presses CANCEL" {
  _tui_can_display() { return 0; }
  whiptail() { return 1; }
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_ok_cancel_box "Report" "$BATS_TEST_TMPDIR/report" < /dev/null
  [ "$status" -eq 1 ]
  assert_output --partial "CANCEL"
}

@test "_tui_ok_cancel_box empty title" {
  printf 'a line\n' > "$BATS_TEST_TMPDIR/report"
  run _tui_ok_cancel_box "" "$BATS_TEST_TMPDIR/report"
  [ "$status" -eq 10 ]
  [[ "$output" == *"TITLE: empty"* ]]
}

@test "_tui_ok_cancel_box missing file" {
  run _tui_ok_cancel_box "title" "$BATS_TEST_TMPDIR/no-such-file"
  [ "$status" -eq 10 ]
  [[ "$output" == *"does not exist"* ]]
}

@test "_tui_input_box prints the answer of the user" {
  _tui_can_ask() { return 0; }
  whiptail() { printf 'node1\n' >&2; return 0; }
  run _tui_input_box "Linux HA" "Node name ?" "" "false"
  assert_success
  assert_output 'node1'
}

@test "_tui_input_box asks a password box when masked is true" {
  _tui_can_ask() { return 0; }
  whiptail() { printf '%s\n' "$*" >&2; return 0; }
  run _tui_input_box "Linux HA" "Password ?" "" "true"
  assert_success
  assert_output --partial "--passwordbox"
}

@test "_tui_input_box prints no answer when the user cancels" {
  _tui_can_ask() { return 0; }
  whiptail() { return 1; }
  run _tui_input_box "Linux HA" "Node name ?" "" "false"
  [ "$status" -eq 1 ]
  refute_output --partial "node1"
}

@test "_tui_input_box cannot ask without a terminal" {
  run _tui_input_box "Linux HA" "Node name ?" "" "false"
  [ "$status" -eq 1 ]
  assert_output --partial "cannot be asked without a terminal"
}

@test "_tui_input_box invalid masked flag" {
  run _tui_input_box "Linux HA" "Node name ?" "" "yes"
  [ "$status" -eq 10 ]
  [[ "$output" == *"MASKED"* ]]
}

@test "_tui_input_box empty prompt" {
  run _tui_input_box "Linux HA" "" "" "false"
  [ "$status" -eq 10 ]
  [[ "$output" == *"PROMPT: empty"* ]]
}

####################################################################################################
# SSH helpers: ssh is stubbed, no host is contacted
####################################################################################################

@test "_ssh_run" {
    _installed () { return 0 ; }
    ssh () { printf '%s\n' "$@" >> "$BATS_TEST_TMPDIR/ssh.log" ; echo "cl1n1" ; return 0 ; }

    run _ssh_run "192.0.2.11" "debian" "hostname"
    assert_success
    assert_output "cl1n1"
    run cat "$BATS_TEST_TMPDIR/ssh.log"
    assert_output "$(printf '%s\n' "-n" "-o" "BatchMode=yes" "-o" "ConnectTimeout=8" "debian@192.0.2.11" "hostname")"
}

@test "_ssh_run => the code of the remote command is forwarded" {
    _installed () { return 0 ; }
    ssh () { return 255 ; }

    run _ssh_run "192.0.2.11" "debian" "true"
    [ "$status" -eq 255 ]
}

@test "_ssh_run => an empty address is an argument error" {
    _installed () { return 0 ; }

    run _ssh_run "" "debian" "true"
    [ "$status" -eq 10 ]
    [[ "$output" == *"ADDRESS: empty"* ]]
}

@test "_ssh_run => an empty user is an argument error" {
    _installed () { return 0 ; }

    run _ssh_run "192.0.2.11" "" "true"
    [ "$status" -eq 10 ]
    [[ "$output" == *"USER: empty"* ]]
}

@test "_ssh_run => an empty command is an argument error" {
    _installed () { return 0 ; }

    run _ssh_run "192.0.2.11" "debian" ""
    [ "$status" -eq 10 ]
    [[ "$output" == *"COMMAND: empty"* ]]
}

@test "_ssh_run => a host without ssh is an argument error" {
    _installed () { return 1 ; }

    run _ssh_run "192.0.2.11" "debian" "true"
    [ "$status" -eq 10 ]
    [[ "$output" == *"ssh not found"* ]]
}

@test "_ssh_probe" {
    _installed () { return 0 ; }
    ssh () { return 0 ; }

    run _ssh_probe "192.0.2.11" "debian"
    assert_success
    assert_output ""
}

@test "_ssh_probe => a refused login is reported on one line" {
    _installed () { return 0 ; }
    ssh () { printf 'ssh: connect to host 192.0.2.11 port 22: No route to host\r\ntrailing\n' >&2 ; return 255 ; }

    run _ssh_probe "192.0.2.11" "debian"
    [ "$status" -eq 255 ]
    assert_output --partial "debian@192.0.2.11"
    assert_output --partial "No route to host trailing"
    refute_output --partial $'\r'
}

@test "_ssh_probe => an empty address is an argument error" {
    _installed () { return 0 ; }

    run _ssh_probe "" "debian"
    [ "$status" -eq 10 ]
    [[ "$output" == *"ADDRESS: empty"* ]]
}

@test "_ssh_feed => every host is probed and the failures are reported" {
    _installed () { return 0 ; }
    _ssh_probe () { if [ "$1" = "192.0.2.12" ] ; then echo "debian@192.0.2.12 : Permission denied (publickey)." ; return 255 ; fi ; return 0 ; }
    report="$BATS_TEST_TMPDIR/report.txt"

    run _ssh_feed "$report" "debian" "$(printf 'cl1n1 192.0.2.11\ncl1n2 192.0.2.12\n')"
    assert_success
    assert_output --partial "cl1n1"
    assert_output --partial "cl1n2"
    run cat "$report"
    assert_output --partial "cl1n2 -> debian@192.0.2.12"
    refute_output --partial "cl1n1 ->"
}

@test "_ssh_feed => a host given alone is its own address" {
    _installed () { return 0 ; }
    _ssh_probe () { printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/probe.log" ; return 1 ; }
    report="$BATS_TEST_TMPDIR/report.txt"

    run _ssh_feed "$report" "debian" "cl1n1"
    assert_success
    run cat "$BATS_TEST_TMPDIR/probe.log"
    assert_output "cl1n1 debian"
}

@test "_ssh_probe => a message made only of log lines is replaced by a placeholder" {
    _installed () { return 0 ; }
    ssh () { return 255 ; }

    run _ssh_probe "192.0.2.11" "debian"
    [ "$status" -eq 255 ]
    assert_output --partial "ssh gave no message"
}

@test "_ssh_probe => VERBOSE does not leak the log into the message" {
    _installed () { return 0 ; }
    VERBOSE=true
    ssh () { echo "ssh: connect failed" >&2 ; return 255 ; }

    run _ssh_probe "192.0.2.11" "debian"
    [ "$status" -eq 255 ]
    [ "${lines[0]}" = "debian@192.0.2.11 : ssh: connect failed" ]
}

@test "_ssh_probe => an empty user is an argument error" {
    _installed () { return 0 ; }

    run _ssh_probe "192.0.2.11" ""
    [ "$status" -eq 10 ]
    [[ "$output" == *"USER: empty"* ]]
}

@test "_ssh_probe => a host without ssh is an argument error" {
    _installed () { return 1 ; }

    run _ssh_probe "192.0.2.11" "debian"
    [ "$status" -eq 10 ]
    [[ "$output" == *"ssh not found"* ]]
}

@test "_ssh_feed => the address is read whatever the blanks around it" {
    _installed () { return 0 ; }
    _ssh_probe () { printf '%s\n' "$1" >> "$BATS_TEST_TMPDIR/probe.log" ; return 0 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/report.txt" "debian" "$(printf 'cl1n1   192.0.2.11\ncl1n2 192.0.2.12 ')"
    assert_success
    run cat "$BATS_TEST_TMPDIR/probe.log"
    assert_line --index 0 "192.0.2.11"
    assert_line --index 1 "192.0.2.12"
}

@test "_ssh_feed => a blank line and a line without a label are ignored" {
    _installed () { return 0 ; }
    _ssh_probe () { printf '%s\n' "$1" >> "$BATS_TEST_TMPDIR/probe.log" ; return 0 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/report.txt" "debian" "$(printf 'cl1n1 192.0.2.11\n\n   \n')"
    assert_success
    run cat "$BATS_TEST_TMPDIR/probe.log"
    assert_output "192.0.2.11"
}

@test "_ssh_feed => one frame per host, then the closing frame" {
    _installed () { return 0 ; }
    _ssh_probe () { return 0 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/report.txt" "debian" "$(printf 'cl1n1 192.0.2.11\ncl1n2 192.0.2.12\n')"
    assert_success
    [ "${lines[0]}" = "XXX" ]
    [ "${lines[1]}" = "33" ]
    [ "${lines[2]}" = "cl1n1" ]
    [ "${lines[3]}" = "XXX" ]
    [ "${lines[6]}" = "cl1n2" ]
    assert_output --partial "Done"
}

@test "_ssh_feed => a report with no failure is empty" {
    _installed () { return 0 ; }
    _ssh_probe () { return 0 ; }
    report="$BATS_TEST_TMPDIR/report.txt"

    run _ssh_feed "$report" "debian" "$(printf 'cl1n1 192.0.2.11\ncl1n2 192.0.2.12\n')"
    assert_success
    run test -f "$report"
    assert_success
    run test -s "$report"
    assert_failure
}

@test "_ssh_feed => a report that cannot be written is an error" {
    _installed () { return 0 ; }
    _ssh_probe () { return 1 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/no-such-dir/report.txt" "debian" "cl1n1 192.0.2.11"
    [ "$status" -eq 1 ]
    assert_output --partial "cannot write"
}

@test "_ssh_feed => a failure without a message still names the host" {
    _installed () { return 0 ; }
    _ssh_probe () { return 255 ; }
    report="$BATS_TEST_TMPDIR/report.txt"

    run _ssh_feed "$report" "debian" "cl1n1 192.0.2.11"
    assert_success
    run cat "$report"
    assert_output --partial "cl1n1 -> ssh gave no message"
}

@test "_ssh_feed => an empty user is an argument error" {
    _installed () { return 0 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/report.txt" "" "cl1n1 192.0.2.11"
    [ "$status" -eq 10 ]
    [[ "$output" == *"USER: empty"* ]]
}

@test "_ssh_feed => a host without ssh is an argument error" {
    _installed () { return 1 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/report.txt" "debian" "cl1n1 192.0.2.11"
    [ "$status" -eq 10 ]
    [[ "$output" == *"ssh not found"* ]]
}

@test "_ssh_feed => an empty host list is an argument error" {
    _installed () { return 0 ; }

    run _ssh_feed "$BATS_TEST_TMPDIR/report.txt" "debian" ""
    [ "$status" -eq 10 ]
    [[ "$output" == *"the label and address list is empty"* ]]
}

@test "_ssh_feed => an empty report path is an argument error" {
    _installed () { return 0 ; }

    run _ssh_feed "" "debian" "cl1n1 192.0.2.11"
    [ "$status" -eq 10 ]
    [[ "$output" == *"REPORT: report file path is empty"* ]]
}

@test "_ssh_run => ssh is called from one place, without reading stdin" {
    # a call is `ssh` after the start of the line, a pipe, a `;`, a `&&`, or a command substitution
    run $GREP -nE '(^|[|;&(]|\$\(|[[:space:]])[[:space:]]*ssh[[:space:]]' "$MY_GIT_DIR/shell/code/lib_shell.sh"
    assert_success
    [ "${#lines[@]}" -eq 1 ]
    [[ "${lines[0]}" == *" -n "* ]]
}
