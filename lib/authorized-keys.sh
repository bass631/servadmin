#!/usr/bin/env bash

install_key() {
    local user=$1 key type blob fingerprint
    read -r -p 'Вставьте публичный SSH-ключ одной строкой: ' key || return "$operation_cancelled"
    read -r type blob _ <<< "$key"
    case $type in
        ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521|sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com) ;;
        *) error 'Укажите публичный ключ OpenSSH без параметров authorized_keys.'; return 1 ;;
    esac
    [[ $blob =~ ^[a-zA-Z0-9+/]+={0,2}$ && $key != *$'\r'* ]] || return 1
    fingerprint=$(printf '%s\n' "$key" | ssh-keygen -l -f /dev/stdin) || return 1

    # Операции в домашнем каталоге выполняются с правами владельца.
    printf '%s\n' "$key" | runuser -u "$user" -- bash -c '
        set -euo pipefail
        umask 077
        read -r key
        cd -- "$HOME"
        [[ ! -L .ssh ]]
        mkdir -p -- .ssh
        cd -- .ssh
        chmod 700 .
        exec 9<.
        flock 9
        file=authorized_keys
        [[ ! -L $file && ( ! -e $file || -f $file ) ]]
        if [[ -f $file ]] && grep -Fxq -- "$key" "$file"; then
            chmod 600 "$file"
            exit
        fi
        temporary=$(mktemp .authorized_keys.XXXXXX)
        trap '\''rm -f -- "$temporary"'\'' EXIT
        if [[ -s $file ]]; then
            cat -- "$file" > "$temporary"
            printf "\n" >> "$temporary"
        fi
        printf "%s\n" "$key" >> "$temporary"
        mv -Tf -- "$temporary" "$file"
    ' || { error 'Не удалось записать ~/.ssh/authorized_keys.'; return 1; }
    printf 'Ключ установлен для %s. Отпечаток: %s\n' "$user" "$fingerprint"
}

install_user_key() {
    local account
    pick_user && install_key "$account"
}
