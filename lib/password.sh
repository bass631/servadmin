#!/usr/bin/env bash

set_password() {
    local user=$1 option password
    printf '\n1. Ввести пароль\n2. Сгенерировать пароль\n0. Отмена\n'
    read -r -p 'Выбор: ' option || return "$operation_cancelled"
    case $option in
        1) passwd -- "$user" ;;
        2)
            password=$(od -An -N16 -tx1 /dev/urandom | tr -d '[:space:]') || return 1
            [[ ${#password} == 32 ]] || return 1
            password="Aa1!$password"
            IFS= read -e -r -i "$password" \
                -p "Пароль для $user (Enter — применить, пустая строка — отменить): " password ||
                return "$operation_cancelled"
            [[ -n $password ]] || return "$operation_cancelled"
            if [[ $password == *$'\n'* || $password == *$'\r'* ]]; then
                error 'Пароль должен занимать одну строку.'
                return 1
            fi
            printf '%s:%s\n' "$user" "$password" | chpasswd || return 1
            printf 'Новый пароль для %s установлен.\n' "$user"
            ;;
        0) return "$operation_cancelled" ;;
        *) error 'Неизвестный вариант.'; return 1 ;;
    esac
}

change_user_password() {
    local account
    pick_user && set_password "$account"
}
