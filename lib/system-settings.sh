#!/usr/bin/env bash

set_server_timezone() {
    local timezone
    IFS= read -e -r -i 'Europe/Moscow' \
        -p 'Часовой пояс (Enter — применить, пустая строка — отменить): ' timezone ||
        return "$operation_cancelled"
    [[ -n $timezone ]] || return "$operation_cancelled"

    timedatectl -- set-timezone "$timezone" &&
        log_server_status INFO "Установлен часовой пояс $timezone."
}

suggest_server_hostname() {
    local timezone city='' suggestion part
    local consonants='bcdfghjklmnprstvz' vowels='aeiou'
    timezone=$(timedatectl show --property=Timezone --value 2>/dev/null) || timezone=''
    case $timezone in
        Africa/*|America/*|Antarctica/*|Arctic/*|Asia/*|Atlantic/*|Australia/*|Europe/*|Indian/*|Pacific/*)
            city=${timezone##*/}
            ;;
    esac

    if [[ ! $city =~ ^[a-zA-Z]{2} ]]; then
        read -r -p 'Город сервера латиницей (пустая строка — отменить): ' city ||
            return "$operation_cancelled"
        [[ -n $city ]] || return "$operation_cancelled"
        if [[ ! $city =~ ^[a-zA-Z]{2} ]]; then
            error 'Название города должно начинаться с двух латинских букв.'
            return 1
        fi
    fi

    suggestion=${city:0:2}
    for ((part=0; part<3; part++)); do
        suggestion+=${consonants:RANDOM % ${#consonants}:1}${vowels:RANDOM % ${#vowels}:1}
    done
    printf '%s\n' "${suggestion,,}"
}

set_server_hostname() {
    local suggestion hostname
    local hostname_pattern='^[[:alnum:]]([[:alnum:]-]*[[:alnum:]])?(\.[[:alnum:]]([[:alnum:]-]*[[:alnum:]])?)*$'
    suggestion=$(suggest_server_hostname) || return $?
    IFS= read -e -r -i "$suggestion" \
        -p 'Имя хоста (Enter — применить, пустая строка — отменить): ' hostname ||
        return "$operation_cancelled"
    [[ -n $hostname ]] || return "$operation_cancelled"
    if [[ ! $hostname =~ $hostname_pattern || ${#hostname} -gt 64 ]]; then
        error 'Некорректное имя хоста. Пример: server-01 или server-01.example.org.'
        return 1
    fi

    hostnamectl -- set-hostname "$hostname" &&
        log_server_status INFO "Установлено имя хоста $hostname."
}
