#!/usr/bin/env bash

validate_password_auth_disabled() {
    local effective
    effective=$(effective_ssh_config) || return 1
    grep -Fxq 'passwordauthentication no' <<< "$effective" &&
    grep -Fxq 'kbdinteractiveauthentication no' <<< "$effective" &&
    grep -Fxq 'pubkeyauthentication yes' <<< "$effective"
}

disable_ssh_password_auth() {
    check_ssh_dependencies || return 1
    confirm 'В отдельном сеансе уже проверен вход по ключу с нужными правами?' ||
        return "$operation_cancelled"
    apply_ssh_change password
}
