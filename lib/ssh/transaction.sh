#!/usr/bin/env bash

check_ssh_dependencies() {
    command -v sshd >/dev/null && command -v python3 >/dev/null || {
        error 'Для изменения SSH нужны openssh-server и python3.'
        return 1
    }
    sshd -t
}

effective_ssh_config() {
    sshd -T | awk 'NF { $1 = tolower($1); print }'
}

validate_ssh_configuration() {
    sshd -t || return 1
    case $1 in
        port) validate_ssh_port "$2" ;;
        password) validate_ssh_password_auth "$2" ;;
        root-login) validate_ssh_root_login "$2" ;;
    esac
}

apply_ssh_change() (
    local action=$1 value=$2 previous=${3:-} mode backup unit answer endpoints
    mkdir -p -- "$state_dir" || return 1
    exec 8>"$state_dir/lock" || return 1
    flock -n 8 || { error 'Выполняется другое изменение SSH.'; return 1; }
    [[ ! -e $state_dir/pending ]] || { error 'Есть незавершённое изменение SSH.'; return 1; }
    if systemctl is-active --quiet ssh.socket; then
        mode=socket
    elif systemctl is-active --quiet ssh.service; then
        mode=service
    else
        error 'Не найден активный ssh.service или ssh.socket.'
        return 1
    fi

    backup=$(mktemp -d "$backup_root/server-admin-ssh.XXXXXX") || return 1
    unit="server-admin-ssh-rollback-${backup##*.}"
    python3 "$ssh_lib/config.py" "$ssh_dir" "$backup" "$action" "$value" || return 1
    if [[ $mode == socket && $action == port ]]; then
        previous=$(stage_ssh_socket_port "$backup" "$value") || return 1
    fi
    cp -- "$ssh_lib/rollback.sh" "$ssh_lib/runtime.sh" "$backup/" &&
    printf '%s %s %s\n' "$mode" "$action" "$unit" > "$backup/transaction" || return 1
    printf '%s\n' "$backup" > "$state_dir/pending" || return 1
    if ! systemd-run --quiet --unit="$unit" --on-active=3min --timer-property=AccuracySec=1s \
                    /bin/bash "$backup/rollback.sh"; then
        rm -f -- "$state_dir/pending"
        return 1
    fi

    if ! write_ssh_files "$backup" candidate || ! validate_ssh_configuration "$action" "$value" ||
       ! write_ssh_socket "$backup" candidate ||
       ! reload_ssh "$mode" "$action" ||
       { [[ $action == port ]] && ! wait_for_ssh_port "$value" "$previous"; }; then
        error 'Не удалось применить или проверить настройки SSH.'
        rollback_ssh "$backup" && systemctl stop "$unit.timer"
        return 1
    fi

    flock -u 8 || return 1
    printf '\nВ отдельном терминале откройте новое SSH-подключение. Текущий сеанс оставьте открытым.\n'
    case $action in
        port) printf 'Команда с вашего компьютера: ssh -p %s пользователь@сервер\n' "$value" ;;
        password)
            if [[ $value == yes ]]; then
                printf 'Проверьте вход по паролю с вашего компьютера: ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no -p ПОРТ пользователь@сервер\n'
            else
                printf 'Войдите по ключу с отключёнными PasswordAuthentication и KbdInteractiveAuthentication на клиенте.\n'
            fi
            ;;
        root-login)
            case $value in
                no)
                    printf 'Проверьте вход под другим администратором и выполните sudo -v.\n'
                    ;;
                forced-commands-only)
                    printf 'Проверьте вход под другим администратором с sudo и работу ключа root с параметром command=.\n'
                    ;;
                prohibit-password)
                    printf 'Проверьте вход root по ключу или вход под другим администратором и выполните sudo -v.\n'
                    ;;
                yes) printf 'Проверьте вход root с разрешённым способом аутентификации.\n' ;;
            esac
            ;;
    esac
    printf 'Подтвердите изменение после проверки входа и нужных прав. На ответ есть 120 секунд.\n'
    read -r -t 120 -p 'Введите ДА или YES для сохранения (Enter для отката): ' answer || answer=''
    flock 8 || return 1
    if [[ ! -f $state_dir/pending || $(<"$state_dir/pending") != "$backup" ]]; then
        error 'Изменение уже отменено таймером.'
        return "$operation_cancelled"
    fi
    if [[ $answer == ДА || $answer == YES ]]; then
        if [[ $action == port ]] && ! endpoints=$(validate_ssh_listeners "$value" "$previous"); then
            error "Итоговая проверка слушающих сокетов SSH не подтвердила порт $value. Восстанавливаю прежние настройки."
            rollback_ssh "$backup" && systemctl stop "$unit.timer"
            return 1
        fi
        rm -f -- "$state_dir/pending" || return 1
        systemctl stop "$unit.timer" || error 'Таймер уже завершился или не остановлен. Изменение сохранено.'
        printf 'Настройки сохранены. Резервная копия: %s/original\n' "$backup"
        if [[ $action == port ]]; then
            log_ssh_listeners "$value" "$endpoints"
        fi
    else
        rollback_ssh "$backup" && systemctl stop "$unit.timer" || return 1
        return "$operation_cancelled"
    fi
)
