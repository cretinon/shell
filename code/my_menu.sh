#!/bin/bash

# shellcheck source=/dev/null

# my_menu.sh : whiptail menu over every install/*.yaml playbook of the repositories under
# $MY_GIT_DIR, and over the git work trees of $MY_GIT_DIR, run with no argument (`./code/my_menu.sh`).
#
# The main screen offers Ansible playbooks, git and Quit; Ansible playbooks offers RUN ALL, one
# entry per repository and Back, and the screen of a repository offers its RUN ALL, one entry per
# play of its install/*.yaml and Back. Each play runs from the root of its repository with the fleet
# inventory (`MY_MENU_INVENTORY`, `$MY_GIT_DIR/ansible_hosts` by default) and is drawn in a gauge;
# a failure never stops the run, the failed plays are counted and reported once at the end.
# The git screen offers Pull all and Push all: both ask the masked passphrase of ~/.authinfo.gpg,
# decrypt it through `_gpg_decrypt` for the `machine github.com` credential, draw the run in a gauge,
# and report the counts or the git output of each failed repository in a box.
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
MY_MENU_USER=""
MY_MENU_TOKEN=""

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

# call: _my_menu_playbooks ()
# description: Draws the Ansible playbooks top level menu until the user goes back, running every playbook, the menu of a repository, or leaving.
# example: `_my_menu_playbooks` — the Ansible playbooks entry of the main menu
# return: `0` — the user went back to the main menu
_my_menu_playbooks () {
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

# call: _my_menu_credentials ()
# description: Asks the masked passphrase of `$HOME/.authinfo.gpg`, decrypts it into a temporary file removed at once, and sets `MY_MENU_USER` and `MY_MENU_TOKEN` from its `machine github.com` entry.
# example: `_my_menu_credentials` — sets `MY_MENU_USER` and `MY_MENU_TOKEN` for the caller
# return: `0` — `MY_MENU_USER` and `MY_MENU_TOKEN` hold the login and the token of the github.com entry
# return: `1` — the passphrase was cancelled, the decryption failed, or the github.com entry is missing
_my_menu_credentials () {
    _func_start ""

    local __tmp=""
    local __pass=""
    local __entry=""

    MY_MENU_USER=""
    MY_MENU_TOKEN=""

    if ! __tmp=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; _func_end "1" ; return "1" ; fi
    rm -f "$__tmp"
    if ! __pass=$(_tui_input_box "Git" "Passphrase of ~/.authinfo.gpg ?" "" "true") ; then __pass="" ; _error "PASSPHRASE: cancelled" ; _func_end "1" ; return "1" ; fi
    if ! _gpg_decrypt "$HOME/.authinfo.gpg" "$__tmp" "$__pass" ; then
        __pass="" ; rm -f "$__tmp"
        _error "AUTHINFO: cannot decrypt the github.com credential file" ; _func_end "1" ; return "1"
    fi
    __pass=""
    __entry=$(awk '$1 == "machine" && $2 == "github.com" && $3 == "login" && $5 == "password" { print $4, $6 ; exit }' "$__tmp")
    rm -f "$__tmp"
    if ! _exist "$__entry" ; then _error "AUTHINFO: no machine github.com login password entry" ; _func_end "1" ; return "1" ; fi
    read -r MY_MENU_USER MY_MENU_TOKEN <<< "$__entry"
    __entry=""
    if ! _exist "$MY_MENU_TOKEN" ; then MY_MENU_USER="" ; _error "AUTHINFO: the machine github.com entry has no password" ; _func_end "1" ; return "1" ; fi

    _func_end "0" ; return "0"
}

# call: _my_menu_git_repos ()
# description: Prints the name of every git work tree under `$MY_GIT_DIR`, sorted.
# example: `_my_menu_git_repos` — the repositories Pull all and Push all walk through
# return: `0` — the repository names were printed, one per line
_my_menu_git_repos () {
    _func_start ""

    local __result=""
    local __dir=""
    local __name=""

    for __dir in "$MY_GIT_DIR"/*/ ; do
        if _git_is_work_tree "${__dir%/}" > /dev/null 2>&1 ; then
            __name="${__dir%/}"
            __result="${__result}${__name##*/}"$'\n'
        fi
    done

    __result=$(printf '%s' "$__result" | sort)

    echo "$__result"

    _func_end "0" ; return "0"
}

# call: _my_menu_git_pull_all ()
# description: Pulls every repository under `$MY_GIT_DIR` with the github.com credential, drawn in a gauge with one frame per repository and going on when one fails.
# description: Every git output stays in a temporary file: the failed repositories are shown in a textbox, the counts in a message box otherwise.
# example: `_my_menu_git_pull_all` — the Pull all entry of the git menu
# return: `0` — every repository was pulled
# return: `1` — the credential could not be read, at least one repository failed, or the run stopped before the end
_my_menu_git_pull_all () {
    _func_start ""

    local __repos=()
    local __repo=""
    local __index=0
    local __percent=0
    local __total=0
    local __ok=0
    local __failed=0
    local __text=""
    local __report=""
    local __output=""
    local __counts=""
    local __status=()
    local __return=0
    local __gauge=0

    if ! _my_menu_credentials ; then _error "CREDENTIALS: no github.com credential" ; _func_end "1" ; return "1" ; fi

    while IFS= read -r __repo ; do
        if ! _exist "$__repo" ; then continue ; fi
        __repos+=("$__repo")
    done <<< "$(_my_menu_git_repos)"
    __total=${#__repos[@]}

    if ! __report=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; _func_end "1" ; return "1" ; fi
    if ! __output=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; rm -f "$__report" ; _func_end "1" ; return "1" ; fi
    if ! __counts=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; rm -f "$__report" "$__output" ; _func_end "1" ; return "1" ; fi
    chmod 600 "$__report" "$__output" "$__counts"

    (
        unset GIT_CURL_VERBOSE GIT_TRACE GIT_TRACE_CURL GIT_TRACE_PACKET
        for __repo in "${__repos[@]}" ; do
            __index=$((__index + 1))
            __percent=$((__index * 100 / __total))
            printf 'XXX\n%s\n%s\nXXX\n' "$__percent" "$__repo ($__index/$__total)"
            if _git_pull "$__repo" "$MY_MENU_USER" "$MY_MENU_TOKEN" "$MY_GIT_DIR/$__repo" > "$__output" 2>&1 ; then
                __ok=$((__ok + 1))
            else
                __failed=$((__failed + 1))
                printf '== %s ==\n' "$__repo" >> "$__report"
                __text=$(< "$__output")
                printf '%s\n' "${__text//"$MY_MENU_TOKEN"/<redacted>}" >> "$__report"
            fi
        done
        printf '%s %s\n' "$__ok" "$__failed" > "$__counts"
        printf 'XXX\n100\nDone\nXXX\n'
        if [ "$__failed" -gt 0 ] ; then exit 1 ; fi
        exit 0
    ) | _tui_gauge "git pull" "Pulling every repository ..."
    __status=("${PIPESTATUS[@]}")
    __return="${__status[0]}"
    __gauge="${__status[1]:-0}"
    MY_MENU_USER="" ; MY_MENU_TOKEN=""

    if ! read -r __ok __failed < "$__counts" ; then __ok=0 ; __failed=0 ; fi

    if [ -s "$__report" ] ; then _tui_textbox "git pull - failures" "$__report" ; fi
    rm -f "$__report" "$__output" "$__counts"

    if [ "$__gauge" -ne 0 ] ; then _error "PULL: the gauge returned $__gauge, the run stopped before the end" ; _func_end "1" ; return "1" ; fi
    if [ "$__failed" -gt 0 ] ; then _error "PULL: $__failed repositories failed" ; _func_end "1" ; return "1" ; fi
    if [ "$__return" -ne 0 ] ; then _error "PULL: the loop returned $__return before the end of the run" ; _func_end "1" ; return "1" ; fi

    _tui_message "Pull all" "$__ok repositories pulled"

    _func_end "$__return" ; return "$__return"
}

# call: _my_menu_git_push_all ()
# description: Pushes the current branch of every repository ahead of its upstream, with the github.com token in the environment and never forced, drawn in a gauge with one frame per repository.
# description: Every git output stays in a temporary file: the failed repositories are shown in a textbox, the counts in a message box otherwise.
# example: `_my_menu_git_push_all` — the Push all entry of the git menu
# return: `0` — every repository was pushed or already up to date
# return: `1` — the credential could not be read, at least one repository failed, or the run stopped before the end
_my_menu_git_push_all () {
    _func_start ""

    local __repos=()
    local __repo=""
    local __dir=""
    local __ahead=""
    local __token=""
    local __label=""
    local __text=""
    local __index=0
    local __percent=0
    local __total=0
    local __ok=0
    local __uptodate=0
    local __failed=0
    local __report=""
    local __output=""
    local __counts=""
    local __status=()
    local __return=0
    local __gauge=0

    if ! _my_menu_credentials ; then _error "CREDENTIALS: no github.com credential" ; _func_end "1" ; return "1" ; fi
    __token="$MY_MENU_TOKEN"

    while IFS= read -r __repo ; do
        if ! _exist "$__repo" ; then continue ; fi
        __repos+=("$__repo")
    done <<< "$(_my_menu_git_repos)"
    __total=${#__repos[@]}

    if ! __report=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; _func_end "1" ; return "1" ; fi
    if ! __output=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; rm -f "$__report" ; _func_end "1" ; return "1" ; fi
    if ! __counts=$(_tmp_file) ; then _error "TMP: cannot create a temporary file" ; rm -f "$__report" "$__output" ; _func_end "1" ; return "1" ; fi
    chmod 600 "$__report" "$__output" "$__counts"

    (
        unset GIT_CURL_VERBOSE GIT_TRACE GIT_TRACE_CURL GIT_TRACE_PACKET
        for __repo in "${__repos[@]}" ; do
            __index=$((__index + 1))
            __percent=$((__index * 100 / __total))
            __dir="$MY_GIT_DIR/$__repo"
            __label="$__repo ($__index/$__total)"
            if ! __ahead=$(_git_commits_ahead "$__dir" 2> "$__output") ; then
                printf 'XXX\n%s\n%s\nXXX\n' "$__percent" "$__label"
                __failed=$((__failed + 1))
                printf '== %s ==\n' "$__repo" >> "$__report"
                __text=$(< "$__output")
                printf '%s\n' "${__text//"$__token"/<redacted>}" >> "$__report"
                continue
            fi
            if [ "$__ahead" = "0" ] ; then
                __uptodate=$((__uptodate + 1))
                printf 'XXX\n%s\n%s\nXXX\n' "$__percent" "$__label up to date"
                continue
            fi
            printf 'XXX\n%s\n%s\nXXX\n' "$__percent" "$__label"
            if GIT_TERMINAL_PROMPT=0 __TOKEN="$__token" git -C "$__dir" -c credential.helper= -c credential.helper="!f() { echo username=x-access-token; echo password=\$__TOKEN; }; f" push >> "$__output" 2>&1 ; then
                __ok=$((__ok + 1))
            else
                __failed=$((__failed + 1))
                printf '== %s ==\n' "$__repo" >> "$__report"
                __text=$(< "$__output")
                printf '%s\n' "${__text//"$__token"/<redacted>}" >> "$__report"
            fi
        done
        printf '%s %s %s\n' "$__ok" "$__uptodate" "$__failed" > "$__counts"
        printf 'XXX\n100\nDone\nXXX\n'
        if [ "$__failed" -gt 0 ] ; then exit 1 ; fi
        exit 0
    ) | _tui_gauge "git push" "Pushing every repository ..."
    __status=("${PIPESTATUS[@]}")
    __return="${__status[0]}"
    __gauge="${__status[1]:-0}"
    __token="" ; MY_MENU_USER="" ; MY_MENU_TOKEN=""

    if ! read -r __ok __uptodate __failed < "$__counts" ; then __ok=0 ; __uptodate=0 ; __failed=0 ; fi

    if [ -s "$__report" ] ; then _tui_textbox "git push - failures" "$__report" ; fi
    rm -f "$__report" "$__output" "$__counts"

    if [ "$__gauge" -ne 0 ] ; then _error "PUSH: the gauge returned $__gauge, the run stopped before the end" ; _func_end "1" ; return "1" ; fi
    if [ "$__failed" -gt 0 ] ; then _error "PUSH: $__failed repositories failed" ; _func_end "1" ; return "1" ; fi
    if [ "$__return" -ne 0 ] ; then _error "PUSH: the loop returned $__return before the end of the run" ; _func_end "1" ; return "1" ; fi

    _tui_message "Push all" "$__ok pushed, $__uptodate up to date"

    _func_end "$__return" ; return "$__return"
}

# call: _my_menu_git ()
# description: Draws the git menu until the user goes back, pulling every repository or pushing every one of them.
# example: `_my_menu_git` — the git entry of the main menu
# return: `0` — the user went back to the main menu
_my_menu_git () {
    _func_start ""

    local __choice=""
    local __entries=()

    __entries=("PULL" "Pull all" "PUSH" "Push all" "BACK" "back to the main menu")

    while true ; do
        if ! __choice=$(_tui_menu "Git" "Choose an action:" 12 78 3 "${__entries[@]}") ; then break ; fi
        case "$__choice" in
            PULL ) _my_menu_git_pull_all ;;
            PUSH ) _my_menu_git_push_all ;;
            BACK ) break ;;
        esac
    done

    _func_end "0" ; return "0"
}

# call: _my_menu_main ()
# description: Draws the main menu until the user quits, opening the Ansible playbooks menu or the git menu.
# example: `_my_menu_main` — the entry point of a direct run
# return: `0` — the user quit the menu
_my_menu_main () {
    _func_start ""

    local __choice=""
    local __entries=()

    __entries=("PLAYBOOKS" "Ansible playbooks" "GIT" "git" "QUIT" "leave the menu")

    while true ; do
        if ! __choice=$(_tui_menu "My Menu" "Choose a menu:" 12 78 3 "${__entries[@]}") ; then break ; fi
        case "$__choice" in
            PLAYBOOKS ) _my_menu_playbooks ;;
            GIT ) _my_menu_git ;;
            QUIT ) break ;;
        esac
    done

    _func_end "0" ; return "0"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]] ; then
    _my_menu_main
    MY_MENU_RETURN=$?
    exit "$MY_MENU_RETURN"
fi
