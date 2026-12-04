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
    local suggestion='' part
    local consonants='bcdfghjklmnprstvz' vowels='aeiou'

    for ((part=0; part<4; part++)); do
        suggestion+=${consonants:RANDOM % ${#consonants}:1}${vowels:RANDOM % ${#vowels}:1}
    done
    printf '%s\n' "$suggestion"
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

reboot_server() {
    confirm 'Перезагрузить сервер? Текущие SSH-подключения будут прерваны.' ||
        return "$operation_cancelled"
    request_server_reboot
}

request_server_reboot() {
    systemctl reboot || return $?
    server_reboot_requested=1
}

server_reboot_required() {
    local kernel_status
    [[ ! -e /run/reboot-required ]] || return 0
    command -v needrestart >/dev/null || return 1
    kernel_status=$(needrestart -b -k 2>/dev/null) || return 1
    grep -Eq '^NEEDRESTART-KSTA: [23]$' <<< "$kernel_status"
}
