#!/usr/bin/env bash

ssh_root_login_mode() {
    effective_ssh_config | awk '
        $1 == "permitrootlogin" {
            print ($2 == "without-password" ? "prohibit-password" : $2)
            found = 1
        }
        END { exit !found }
    '
}

validate_ssh_root_login() {
    local current
    current=$(ssh_root_login_mode) && [[ $current == "$1" ]]
}

change_ssh_root_login() {
    local mode=$1
    check_ssh_dependencies || return 1
    case $mode in
        no|forced-commands-only)
            confirm 'В отдельном сеансе уже проверен вход под другим администратором и доступ к sudo?' ||
                return "$operation_cancelled"
            ;;
        prohibit-password)
            confirm 'Уже проверен вход root по ключу или вход под другим администратором с sudo?' ||
                return "$operation_cancelled"
            ;;
        yes)
            confirm 'Разрешить вход root согласно общей политике SSH?' || return "$operation_cancelled"
            ;;
    esac
    apply_ssh_change root-login "$mode"
}
