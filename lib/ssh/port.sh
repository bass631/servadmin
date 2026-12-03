#!/usr/bin/env bash

ssh_listener() {
    local output
    output=$(ss -H -ltnp "sport = :$1") || return 2
    [[ $output == *'("sshd'* || $output == *'("systemd",pid=1,'* ]]
}

validate_ssh_port() {
    local port=$1
    effective_ssh_config | awk -v desired="$port" '
        $1 == "port" { if ($2 != desired) wrong = 1; found = 1 }
        $1 == "listenaddress" && $2 !~ (":" desired "$") { wrong = 1 }
        END { exit (!found || wrong) }
    '
}

validate_ssh_listeners() {
    local port=$1 previous=$2 old status
    ssh_listener "$port" || return 1
    while read -r old; do
        [[ -n $old && $old != "$port" ]] || continue
        ssh_listener "$old" && return 1
        status=$?
        [[ $status == 1 ]] || return 1
    done <<< "$previous"
}

wait_for_ssh_port() {
    local port=$1 previous=$2 attempt
    for ((attempt=0; attempt<10; attempt++)); do
        validate_ssh_listeners "$port" "$previous" && return 0
        sleep 1
    done
    return 1
}

change_ssh_port() {
    local port effective previous listen
    check_ssh_dependencies || return 1
    effective=$(effective_ssh_config) || return 1
    previous=$(awk '$1 == "listenaddress" { sub(/^.*:/, "", $2); print $2 }' <<< "$effective" | sort -u)
    printf 'Порты из текущей конфигурации SSH: %s\n' "${previous//$'\n'/, }"
    read -r -p 'Новый SSH-порт (1–65535): ' port || return "$operation_cancelled"
    if [[ ! $port =~ ^[0-9]{1,5}$ ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
        error 'Недопустимый SSH-порт.'
        return 1
    fi
    port=$((10#$port))
    if [[ $previous == "$port" ]] && ssh_listener "$port"; then
        printf 'SSH уже слушает порт %s.\n' "$port"
        return 0
    fi
    listen=$(ss -H -ltn "sport = :$port") || return 1
    [[ -z $listen ]] || { error "TCP-порт $port уже занят."; return 1; }
    printf 'Разрешите входящий TCP-порт %s в сетевых фильтрах сервера и провайдера.\n' "$port"
    confirm 'Новый порт открыт для подключения?' || return "$operation_cancelled"
    apply_ssh_change port "$port" "$previous"
}
