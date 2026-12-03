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

remove_user_key() {
    local account
    pick_user || return $?

    runuser -u "$account" -- bash -c '
        set -euo pipefail
        umask 077
        cancelled=$1
        command -v ssh-keygen >/dev/null || { printf "%s\n" "Не найдена команда ssh-keygen." >&2; exit 1; }
        cd -- "$HOME"
        [[ ! -L .ssh ]] || { printf "%s\n" "Каталог ~/.ssh является символической ссылкой." >&2; exit 1; }
        if [[ ! -e .ssh ]]; then
            printf "%s\n" "В ~/.ssh/authorized_keys нет ключей."
            exit 0
        fi
        cd -- .ssh
        exec 9<.
        flock 9
        file=authorized_keys
        [[ ! -L $file && ( ! -e $file || -f $file ) ]] ||
            { printf "%s\n" "Ожидается обычный файл ~/.ssh/authorized_keys." >&2; exit 1; }
        if [[ ! -s $file ]]; then
            printf "%s\n" "В ~/.ssh/authorized_keys нет ключей."
            exit 0
        fi

        snapshot=$(mktemp .authorized_keys.XXXXXX)
        temporary=
        trap '\''rm -f -- "$snapshot" "$temporary"'\'' EXIT
        cat -- "$file" > "$snapshot"
        declare -a fingerprints=() line_keys=() deletions=()
        declare -A listed=()
        line_number=0
        while IFS= read -r line || [[ -n $line ]]; do
            ((++line_number))
            [[ ! $line =~ ^[[:space:]]*(#|$) ]] || continue
            info=$(printf "%s\n" "$line" | ssh-keygen -l -E sha256 -f /dev/stdin 2>/dev/null) || continue
            read -r _ fingerprint _ <<< "$info"
            [[ $fingerprint =~ ^SHA256:[a-zA-Z0-9+/]+$ ]] || continue
            line_keys[$line_number]=$fingerprint
            if [[ ! ${listed[$fingerprint]+yes} ]]; then
                listed[$fingerprint]=1
                fingerprints+=("$fingerprint")
                printf "%d. %s\n" "${#fingerprints[@]}" "$fingerprint"
            fi
        done < "$snapshot"

        count=${#fingerprints[@]}
        if (( count == 0 )); then
            printf "%s\n" "В ~/.ssh/authorized_keys нет распознанных ключей."
            exit 0
        fi
        read -r -p "Номер ключа для удаления (0 — отмена): " selection || exit "$cancelled"
        [[ $selection != 0 ]] || exit "$cancelled"
        if [[ ! $selection =~ ^[1-9][0-9]*$ || ${#selection} -gt ${#count} ]] || (( selection > count )); then
            printf "%s\n" "Некорректный номер ключа." >&2
            exit 1
        fi
        fingerprint=${fingerprints[selection-1]}
        read -r -p "Удалить ключ $fingerprint? [y/N] " answer || exit "$cancelled"
        case $answer in
            y|Y|да|Да|ДА) ;;
            *) exit "$cancelled" ;;
        esac

        for line_number in "${!line_keys[@]}"; do
            if [[ ${line_keys[$line_number]} == "$fingerprint" ]]; then
                deletions+=(-e "${line_number}d")
            fi
        done
        temporary=$(mktemp .authorized_keys.XXXXXX)
        sed "${deletions[@]}" -- "$snapshot" > "$temporary"
        if [[ -L $file || ! -f $file ]] || ! cmp -s -- "$snapshot" "$file"; then
            printf "%s\n" "Файл authorized_keys изменился. Откройте список ключей заново." >&2
            exit 1
        fi
        mv -Tf -- "$temporary" "$file"
        printf "Удалён ключ %s.\n" "$fingerprint"
    ' bash "$operation_cancelled"
}
