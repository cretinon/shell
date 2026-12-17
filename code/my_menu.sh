#!/bin/bash

# shellcheck source=/dev/null

# my_menu.sh : whiptail menu over every install/*.yaml playbook of the repositories under
# $MY_GIT_DIR, run with no argument (`./code/my_menu.sh`).
#
# The top screen offers RUN ALL, one entry per repository and Quit; the screen of a repository
# offers its RUN ALL, one entry per play of its install/*.yaml and Back. Each play runs from the
# root of its repository with the fleet inventory (`MY_MENU_INVENTORY`, `$MY_GIT_DIR/ansible_hosts`
# by default) and is drawn in a gauge; a failure never stops the run, the failed plays are counted
# and reported once at the end.
#
# Sourcing this file (`. ./code/my_menu.sh`) only defines its functions: the menu is drawn by a
# direct run.

if [[ -z "${MY_GIT_DIR:-}" ]] ; then echo "MY_GIT_DIR EMPTY, please \`export MY_GIT_DIR=\"/root/git\"\`" ; exit 1 ; fi
if [ ! -e "$MY_GIT_DIR/shell/code/lib_shell.sh" ] ; then echo "Missing $MY_GIT_DIR/shell/code/lib_shell.sh" ; exit 1 ; fi

# The journal is system-wide, and a TUI has no business writing to it.
export SYSLOG=false

if [ -z "${DEBUG:-}" ]   ; then export DEBUG=false ; fi
if [ -z "${VERBOSE:-}" ] ; then export VERBOSE=false ; fi

source "$MY_GIT_DIR/shell/code/lib_shell.sh"

MY_MENU_INVENTORY="${MY_MENU_INVENTORY:-$MY_GIT_DIR/ansible_hosts}"
MY_MENU_RETURN=0

####################################################################################################
########################################## My Menu #################################################
####################################################################################################

# call: _my_menu_repositories ()
# description: Prints the name of every repository under `$MY_GIT_DIR` that holds at least one `install/*.yaml` play, sorted.
# example: `_my_menu_repositories` — the entries of the top level menu
# return: `0` — the repository names were printed, one per line
_my_menu_repositories () {
    _func_start

    local __result=""
    local __play=""
    local __path=""

    for __play in "$MY_GIT_DIR"/*/install/*.yaml ; do
        if [ -e "$__play" ] ; then
            __path="${__play#"$MY_GIT_DIR"/}"
            __result="${__result}${__path%%/*}"$'\n'
        fi
    done

    __result=$(printf '%s' "$__result" | sort -u)

    echo "$__result"

    _func_end "0" ; return "0"
}

# call: _my_menu_plays ($1:repository)
# description: Prints the plays (`install/<play>.yaml`) of one repository, sorted.
# example: `_my_menu_plays "grafana"` — the plays the menu of the grafana repository offers
# return: `0` — the plays were printed, one per line
# return: `10` (`ERROR_ARGV`) — the repository name is empty
_my_menu_plays () {
    _func_start "$@"

    local __repo="$1"
    local __result=""
    local __prefix=""
    local __play=""

    if ! _exist "$__repo" ; then _error "REPOSITORY: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __prefix="$MY_GIT_DIR/$__repo/install/"

    for __play in "$__prefix"*.yaml ; do
        if [ -e "$__play" ] ; then __result="${__result}install/${__play#"$__prefix"}"$'\n' ; fi
    done

    __result=$(printf '%s' "$__result" | sort)

    echo "$__result"

    _func_end "0" ; return "0"
}

# call: _my_menu_run ($1:repository) ($2:play)
# description: Runs one play of one repository from the root of that repository with the fleet inventory, through the runtime gauge.
# example: `_my_menu_run "grafana" "install/grafana.yaml"`
# return: `0` — the play succeeded
# return: `other` — the exit code the play returned
# return: `10` (`ERROR_ARGV`) — the repository or the play is empty
_my_menu_run () {
    _func_start "$@"

    local __repo="$1"
    local __play="$2"
    local __return=0

    if ! _exist "$__repo" ; then _error "REPOSITORY: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi
    if ! _exist "$__play" ; then _error "PLAY: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    _tui_gauge_playbook "$__play" "$MY_GIT_DIR/$__repo" "$MY_MENU_INVENTORY"
    __return=$?

    _func_end "$__return" ; return "$__return"
}

# call: _my_menu_run_all [$1:repository]
# description: Runs every play of one repository, or of every repository when no repository is given, counting the failures and reporting the failed plays in a box at the end.
# example: `_my_menu_run_all "grafana"` — every play of the grafana repository
# example: `_my_menu_run_all` — every play of every repository
# return: `0` — every play succeeded
# return: `1` — at least one play failed
_my_menu_run_all () {
    _func_start "$@"

    local __filter="$1"
    local __repos=""
    local __repo=""
    local __plays=""
    local __play=""
    local __failed=""
    local __failures=0
    local __runs=0

    if _exist "$__filter" ; then __repos="$__filter" ; else __repos=$(_my_menu_repositories) ; fi

    while IFS= read -r __repo ; do
        if ! _exist "$__repo" ; then continue ; fi
        __plays=$(_my_menu_plays "$__repo")
        while IFS= read -r __play ; do
            if ! _exist "$__play" ; then continue ; fi
            __runs=$((__runs + 1))
            if ! _my_menu_run "$__repo" "$__play" ; then
                __failures=$((__failures + 1))
                __failed="${__failed}${__repo}/${__play}"$'\n'
            fi
        done <<< "$__plays"
    done <<< "$__repos"

    if [ "$__failures" -gt 0 ] ; then
        _tui_message "Playbooks failed" "$__failures of $__runs playbooks failed:"$'\n'"$__failed"
        _error "PLAYBOOKS: $__failures of $__runs failed" ; _func_end "1" ; return "1"
    fi

    _tui_message "Playbooks" "$__runs playbooks succeeded"

    _func_end "0" ; return "0"
}

# call: _my_menu_repository ($1:repository)
# description: Draws the menu of one repository until the user goes back, running its RUN ALL or the chosen play.
# example: `_my_menu_repository "grafana"` — the menu of the grafana repository
# return: `0` — the user went back to the top level menu
# return: `10` (`ERROR_ARGV`) — the repository name is empty
_my_menu_repository () {
    _func_start "$@"

    local __repo="$1"
    local __plays=""
    local __play=""
    local __name=""
    local __choice=""
    local __entries=()
    local __list=0
    local __height=0
    local __rows=0

    if ! _exist "$__repo" ; then _error "REPOSITORY: empty" ; _func_end "$ERROR_ARGV" ; return "$ERROR_ARGV" ; fi

    __entries=("ALL" "every playbook of $__repo")

    __plays=$(_my_menu_plays "$__repo")
    while IFS= read -r __play ; do
        if ! _exist "$__play" ; then continue ; fi
        __name="${__play##*/}"
        __name="${__name%.yaml}"
        __entries+=("$__play" "$__name")
    done <<< "$__plays"
    __entries+=("BACK" "back to the repositories")

    __list=$(( ${#__entries[@]} / 2 ))

    __rows=$(tput lines 2>/dev/null)
    if ! _is_numeric "$__rows" ; then __rows=24 ; fi
    __height=$(( __list + 8 ))
    if [ "$__height" -gt "$(( __rows - 2 ))" ] ; then __height=$(( __rows - 2 )) ; fi
    __list=$(( __height - 8 ))
    if [ "$__list" -lt 1 ] ; then __list=1 ; fi

    while true ; do
        if ! __choice=$(_tui_menu "Playbooks of $__repo" "Choose a playbook:" "$__height" 78 "$__list" "${__entries[@]}") ; then break ; fi
        case "$__choice" in
            ALL )  _my_menu_run_all "$__repo" ;;
            BACK ) break ;;
            * )    _my_menu_run "$__repo" "$__choice" ;;
        esac
    done

    _func_end "0" ; return "0"
}

# call: _my_menu_main ()
# description: Draws the top level menu until the user quits, running every playbook, the menu of a repository, or leaving.
# example: `_my_menu_main` — the entry point of a direct run
# return: `0` — the user quit the menu
_my_menu_main () {
    _func_start

    local __repos=""
    local __repo=""
    local __choice=""
    local __entries=()
    local __list=0
    local __height=0
    local __rows=0

    __entries=("ALL" "every playbook of every repository")

    __repos=$(_my_menu_repositories)
    while IFS= read -r __repo ; do
        if ! _exist "$__repo" ; then continue ; fi
        __entries+=("$__repo" "the playbooks of $__repo")
    done <<< "$__repos"
    __entries+=("QUIT" "leave the menu")

    __list=$(( ${#__entries[@]} / 2 ))

    __rows=$(tput lines 2>/dev/null)
    if ! _is_numeric "$__rows" ; then __rows=24 ; fi
    __height=$(( __list + 8 ))
    if [ "$__height" -gt "$(( __rows - 2 ))" ] ; then __height=$(( __rows - 2 )) ; fi
    __list=$(( __height - 8 ))
    if [ "$__list" -lt 1 ] ; then __list=1 ; fi

    while true ; do
        if ! __choice=$(_tui_menu "Playbooks of $MY_GIT_DIR" "Choose a repository:" "$__height" 78 "$__list" "${__entries[@]}") ; then break ; fi
        case "$__choice" in
            ALL )  _my_menu_run_all ;;
            QUIT ) break ;;
            * )    _my_menu_repository "$__choice" ;;
        esac
    done

    _func_end "0" ; return "0"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]] ; then
    _my_menu_main
    MY_MENU_RETURN=$?
    exit "$MY_MENU_RETURN"
fi
