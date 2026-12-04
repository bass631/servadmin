#!/usr/bin/env bash

generate_user_ssh_keypair() {
    local account filename status
    pick_user || return $?

    while true; do
        read -r -p 'Имя файла ключа [id_ed25519, 0 — отмена]: ' filename ||
            return "$operation_cancelled"
        filename=${filename:-id_ed25519}
        [[ $filename != 0 ]] || return "$operation_cancelled"
        if [[ ! $filename =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ || $filename == *.pub ]]; then
            error 'Укажите имя файла без пути и расширения .pub.'
            continue
        fi

        status=0
        runuser -u "$account" -- bash -c '
            set -euo pipefail
            umask 077
            name=$1
            cd -- "$HOME"
            [[ ! -L .ssh ]] || { printf "%s\n" "Каталог ~/.ssh является символической ссылкой." >&2; exit 1; }
            mkdir -p -- .ssh
            cd -- .ssh
            chmod 700 .
            exec 9<.
            flock 9
            if [[ -e $name || -L $name || -e $name.pub || -L $name.pub ]]; then
                exit 17
            fi
            staging=$(mktemp -d .servadmin-keypair.XXXXXX)
            trap '\''rm -rf -- "$staging"'\'' EXIT
            ssh-keygen -q -t ed25519 -f "$staging/key"
            ln -T -- "$staging/key" "$name"
            if ! ln -T -- "$staging/key.pub" "$name.pub"; then
                rm -f -- "$name"
                exit 1
            fi
            printf "Публичный ключ: %s/%s.pub\n" "$PWD" "$name"
            ssh-keygen -l -E sha256 -f "$name.pub"
        ' bash "$filename" || status=$?
        if (( status != 17 )); then
            return "$status"
        fi
        error "Имя $filename уже занято. Выберите другое."
    done
}

public_key_fingerprint() {
    local user=$1 filename=$2 info fingerprint
    info=$(runuser -u "$user" -- bash -c '
        set -euo pipefail
        file=$HOME/.ssh/$1
        if [[ -L $HOME/.ssh || -L $file || ! -f $file ]]; then
            printf "%s\n" "Ожидается обычный файл публичного ключа в ~/.ssh." >&2
            exit 1
        fi
        mapfile -t lines < "$file"
        if (( ${#lines[@]} != 1 )); then
            printf "%s\n" "Файл .pub должен содержать один публичный ключ." >&2
            exit 1
        fi
        read -r type blob _ <<< "${lines[0]}"
        if [[ ! $type =~ ^(ssh-|ecdsa-|sk-) || ! $blob =~ ^[a-zA-Z0-9+/]+={0,2}$ ]]; then
            printf "%s\n" "Укажите файл публичного ключа OpenSSH." >&2
            exit 1
        fi
        ssh-keygen -l -E sha256 -f "$file"
    ' bash "$filename") || return $?
    read -r _ fingerprint _ <<< "$info"
    [[ $fingerprint =~ ^SHA256:[a-zA-Z0-9+/]+$ ]] || return 1
    printf '%s\n' "$fingerprint"
}

manage_remote_ssh_key() {
    local action=$1 account filename fingerprint host port remote_user destination
    pick_user || return $?
    read -r -p 'Имя локального файла .pub в ~/.ssh [id_ed25519.pub]: ' filename ||
        return "$operation_cancelled"
    filename=${filename:-id_ed25519.pub}
    if [[ ! $filename =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*\.pub$ ]]; then
        error 'Укажите имя файла .pub без пути.'
        return 1
    fi
    fingerprint=$(public_key_fingerprint "$account" "$filename") || return $?

    read -r -p 'Адрес удалённого сервера: ' host || return "$operation_cancelled"
    if [[ ! $host =~ ^[a-zA-Z0-9:][a-zA-Z0-9.:%_-]*$ ]]; then
        error 'Укажите имя хоста, IPv4 или IPv6.'
        return 1
    fi
    read -r -p 'SSH-порт удалённого сервера [22]: ' port || return "$operation_cancelled"
    port=${port:-22}
    if [[ ! $port =~ ^[0-9]{1,5}$ ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
        error 'Недопустимый SSH-порт.'
        return 1
    fi
    port=$((10#$port))
    read -r -p 'Имя удалённого пользователя: ' remote_user || return "$operation_cancelled"
    if [[ ! $remote_user =~ ^[a-zA-Z_][a-zA-Z0-9_.-]*[$]?$ ]]; then
        error 'Недопустимое имя удалённого пользователя.'
        return 1
    fi
    destination=$remote_user@$host
    printf 'Удалённая учётная запись: %s (порт %s). Отпечаток ключа: %s\n' \
        "$destination" "$port" "$fingerprint"

    if [[ $action == install ]]; then
        runuser -u "$account" -- bash -c '
            exec ssh-copy-id -i "$HOME/.ssh/$1" -p "$2" \
                -o StrictHostKeyChecking=ask -o ForwardAgent=no -o ClearAllForwardings=yes "$3"
        ' bash "$filename" "$port" "$destination"
    else
        confirm 'Удалить выбранный ключ с удалённого сервера?' || return "$operation_cancelled"
        runuser -u "$account" -- ssh -T -p "$port" \
            -o StrictHostKeyChecking=ask -o ForwardAgent=no -o ClearAllForwardings=yes \
            "$destination" bash -s -- "$fingerprint" < "$ssh_lib/remove-remote-key.sh"
    fi
}
