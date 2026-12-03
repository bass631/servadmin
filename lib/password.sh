#!/usr/bin/env bash

set_password() {
    local user=$1 option password
    printf '\n1. Ввести пароль\n2. Сгенерировать пароль\n0. Отмена\n'
    read -r -p 'Выбор: ' option || return 1
    case $option in
        1) passwd -- "$user" ;;
        2)
            password=$(od -An -N16 -tx1 /dev/urandom | tr -d '[:space:]') || return 1
            [[ ${#password} == 32 ]] || return 1
            password="Aa1!$password"
            printf '%s:%s\n' "$user" "$password" | chpasswd || return 1
            printf 'Новый пароль для %s: %s\n' "$user" "$password"
            ;;
        0) return 0 ;;
        *) error 'Неизвестный вариант.'; return 1 ;;
    esac
}
