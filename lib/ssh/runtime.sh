#!/usr/bin/env bash

ssh_dir=/etc/ssh
state_dir=/run/server-admin
backup_root=/var/backups
ssh_socket_dropin=/etc/systemd/system/ssh.socket.d/99-servadmin-port.conf

write_ssh_files() {
    local backup=$1 version=$2 source relative destination temporary
    for source in "$backup/$version/sshd_config" "$backup/$version"/sshd_config.d/*.conf; do
        [[ -f $source ]] || continue
        relative=${source#"$backup/$version/"}
        destination=$ssh_dir/$relative
        temporary=$(mktemp "$destination.server-admin.XXXXXX") || return 1
        if ! cp --preserve=all -- "$backup/original/$relative" "$temporary" ||
           { [[ $version == candidate ]] && ! cat -- "$source" > "$temporary"; } ||
           ! mv -Tf -- "$temporary" "$destination"; then
            rm -f -- "$temporary"
            return 1
        fi
    done
}

write_ssh_socket() {
    local backup=$1 version=$2 source temporary
    [[ -f $backup/candidate/ssh.socket.conf ]] || return 0
    source=$backup/$version/ssh.socket.conf
    if [[ $version == original && ! -f $source ]]; then
        rm -f -- "$ssh_socket_dropin"
        return
    fi
    mkdir -p -- "${ssh_socket_dropin%/*}" || return 1
    temporary=$(mktemp "$ssh_socket_dropin.XXXXXX") || return 1
    if ! cp --preserve=all -- "$source" "$temporary" ||
       ! mv -Tf -- "$temporary" "$ssh_socket_dropin"; then
        rm -f -- "$temporary"
        return 1
    fi
}

reload_ssh() {
    local mode=$1 action=$2
    if [[ $mode == socket ]]; then
        if [[ $action == port ]]; then
            printf '%s\n' 'SSH: systemctl daemon-reload' >&2
            systemctl daemon-reload || return 1
            if systemctl is-active --quiet ssh.service; then
                if [[ $(systemctl show --property=KillMode --value ssh.service) != process ]]; then
                    printf '%s\n' 'Перезапуск ssh.service может завершить текущие SSH-сеансы. Для перезапуска требуется KillMode=process.' >&2
                    return 1
                fi
                printf '%s\n' 'SSH: systemctl restart ssh.socket ssh.service' >&2
                systemctl restart ssh.socket ssh.service
            else
                printf '%s\n' 'SSH: systemctl restart ssh.socket' >&2
                systemctl restart ssh.socket
            fi
            return
        fi
        # ssh.service может ожидать подключения через активный ssh.socket.
        if ! systemctl is-active --quiet ssh.service; then
            systemctl is-active --quiet ssh.socket
            return
        fi
    fi
    if [[ $action == port ]]; then
        if [[ $(systemctl show --property=KillMode --value ssh.service) == process ]]; then
            printf '%s\n' 'SSH: systemctl restart ssh.service' >&2
            systemctl restart ssh.service
            return
        fi
        printf '%s\n' 'SSH: systemctl reload ssh.service (для перезапуска с сохранением сеансов требуется KillMode=process)' >&2
    fi
    systemctl reload ssh.service
}

rollback_ssh() {
    local backup=$1 mode action unit
    [[ -f $state_dir/pending && $(<"$state_dir/pending") == "$backup" ]] || return 0
    read -r mode action unit < "$backup/transaction" || return 1
    if write_ssh_files "$backup" original && write_ssh_socket "$backup" original &&
       sshd -t && reload_ssh "$mode" "$action"; then
        rm -f -- "$state_dir/pending" || return 1
        printf 'Прежние настройки SSH восстановлены. Копия: %s\n' "$backup"
    else
        printf '%s\n' "Автоматическое восстановление не завершилось. Резервная копия: $backup/original" >&2
        return 1
    fi
}
