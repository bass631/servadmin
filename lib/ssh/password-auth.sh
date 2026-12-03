#!/usr/bin/env bash

validate_ssh_password_auth() {
    local state=$1 effective
    effective=$(effective_ssh_config) || return 1
    grep -Fxq "passwordauthentication $state" <<< "$effective" || return 1
    if [[ $state == no ]]; then
        grep -Fxq 'kbdinteractiveauthentication no' <<< "$effective" &&
        grep -Fxq 'pubkeyauthentication yes' <<< "$effective"
    fi
}

change_ssh_password_auth() {
    local state=$1
    check_ssh_dependencies || return 1
    if [[ $state == no ]]; then
        confirm 'В отдельном сеансе уже проверен вход по ключу с нужными правами?' ||
            return "$operation_cancelled"
    else
        confirm 'Разрешить вход в SSH по паролю?' || return "$operation_cancelled"
    fi
    apply_ssh_change password "$state"
}
