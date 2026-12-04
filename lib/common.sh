#!/usr/bin/env bash

readonly operation_cancelled=125

error() { printf '%s\n' "$*" >&2; }

print_servadmin_header() {
    local accent='' reset=''
    if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]]; then
        accent=$'\033[1;36m'
        reset=$'\033[0m'
    fi
    printf '\n%s%s\n%s\n%s\n%s%s\n\n' "$accent" \
        '╭───────────────────────────────────────────╮' \
        '│                 SERVADMIN                 │' \
        '│        утилита управления сервером        │' \
        '╰───────────────────────────────────────────╯' "$reset"
}

print_submenu_header() {
    local title=$1 color=${2:-33} accent='' reset=''
    if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]]; then
        printf -v accent '\033[1;%sm' "$color"
        reset=$'\033[0m'
    fi
    printf '\n%s%s%s\n\n' "$accent" "$title" "$reset"
}

confirm() {
    local answer
    read -r -p "$1 [y/N] " answer && [[ $answer == [yY] ]]
}
