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
    local LC_ALL=C
    local title=$1 characters border accent='' reset=''
    # У заголовков меню каждый символ занимает одну колонку. Пропускаем байты продолжения UTF-8.
    characters=${title//[$'\200'-$'\277']/}
    printf -v border '%*s' "$(( ${#characters} + 4 ))" ''
    border=${border// /─}
    if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]]; then
        accent=$'\033[1;36m'
        reset=$'\033[0m'
    fi
    printf '\n%s╭%s╮\n│  %s  │\n╰%s╯%s\n\n' "$accent" "$border" "$title" "$border" "$reset"
}

confirm() {
    local answer
    read -r -p "$1 [y/N] " answer && [[ $answer == [yY] ]]
}
