#!/usr/bin/env bash

ssh_listen_endpoints() {
    local port=$1 output socket_listen=''
    output=$(ss -H -ltnp "sport = :$port") || return 2
    if [[ $output == *'("systemd",pid=1,'* ]] && systemctl is-active --quiet ssh.socket; then
        socket_listen=$(systemctl show --property=Listen --value ssh.socket) || return 2
    fi
    awk -v port="$port" -v socket_listen="$socket_listen" '
        BEGIN {
            count = split(socket_listen, fields, /[[:space:]]+/)
            for (i = 1; i < count; i++) {
                if (fields[i + 1] != "(Stream)") continue
                socket[fields[i]] = 1
                # ss может показывать IPv6 wildcard как *:PORT.
                if (fields[i] == "[::]:" port || fields[i] == "*:" port || fields[i] == port) {
                    socket["*:" port] = socket["[::]:" port] = 1
                }
            }
        }
        /\("sshd[^"]*"/ || (($4 in socket) && /\("systemd",pid=1,/) { print $4; found = 1 }
        END { exit !found }
    ' <<< "$output"
}

log_ssh_listeners() {
    local port=$1 endpoints=$2
    log_server_status INFO "SSH слушает TCP-порт $port (${endpoints//$'\n'/, })."
}

validate_ssh_port() {
    local port=$1
    effective_ssh_config | awk -v desired="$port" '
        $1 == "port" { if ($2 != desired) wrong = 1; found = 1 }
        $1 == "listenaddress" && $2 !~ (":" desired "$") { wrong = 1 }
        END { exit (!found || wrong) }
    '
}

stage_ssh_socket_port() {
    local backup=$1 port=$2 listeners streams
    if [[ -L $ssh_socket_dropin || ( -e $ssh_socket_dropin && ! -f $ssh_socket_dropin ) ]]; then
        error "Ожидается обычный файл $ssh_socket_dropin."
        return 1
    fi
    if systemctl is-active --quiet ssh.service &&
       [[ $(systemctl show --property=KillMode --value ssh.service) != process ]]; then
        error 'Смена порта может прервать SSH-сеанс. У ssh.service должен быть KillMode=process.'
        return 1
    fi
    listeners=$(systemctl show --property=Listen --value ssh.socket) || return 1
    streams=$(awk -v port="$port" '
        NF % 2 { invalid = 1 }
        {
            for (i = 1; i < NF; i += 2) {
                if ($(i+1) != "(Stream)" || $i !~ /^([0-9.]+:|\[[[:alnum:].:%_-]+\]:)?[0-9]+$/) {
                    invalid = 1
                    continue
                }
                address = $i
                sub(/[0-9]+$/, port, address)
                if (!seen[address]++) print "ListenStream=" address
                found = 1
            }
        }
        END { exit (invalid || !found) }
    ' <<< "$listeners") || {
        error "Не удалось определить TCP-адреса ssh.socket: $listeners"
        return 1
    }

    mkdir -p -- "$backup/original" "$backup/candidate" || return 1
    if [[ -f $ssh_socket_dropin ]]; then
        cp --preserve=all -- "$ssh_socket_dropin" "$backup/original/ssh.socket.conf" || return 1
    fi
    printf '[Socket]\nListenStream=\n%s\n' "$streams" > "$backup/candidate/ssh.socket.conf" || return 1
    awk '{ for (i = 1; i < NF; i += 2) { sub(/^.*:/, "", $i); print $i } }' <<< "$listeners" | sort -u
}

validate_ssh_listeners() {
    local port=$1 previous=$2 old status endpoints
    endpoints=$(ssh_listen_endpoints "$port") || return 1
    while read -r old; do
        [[ -n $old && $old != "$port" ]] || continue
        ssh_listen_endpoints "$old" >/dev/null && return 1
        status=$?
        [[ $status == 1 ]] || return 1
    done <<< "$previous"
    printf '%s\n' "$endpoints"
}

wait_for_ssh_port() {
    local port=$1 previous=$2 attempt
    for ((attempt=0; attempt<10; attempt++)); do
        validate_ssh_listeners "$port" "$previous" >/dev/null && return 0
        sleep 1
    done
    error "Новый TCP-порт $port не подтверждён или SSH продолжает слушать прежний порт."
    ss -H -ltnp "sport = :$port" >&2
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
    if [[ $previous == "$port" ]] && listen=$(ssh_listen_endpoints "$port"); then
        log_ssh_listeners "$port" "$listen"
        return 0
    fi
    listen=$(ss -H -ltn "sport = :$port") || return 1
    [[ -z $listen ]] || { error "TCP-порт $port уже занят."; return 1; }
    printf 'Разрешите входящий TCP-порт %s в сетевых фильтрах сервера и провайдера.\n' "$port"
    confirm 'Новый порт открыт для подключения?' || return "$operation_cancelled"
    apply_ssh_change port "$port" "$previous"
}
