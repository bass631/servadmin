#!/usr/bin/env bash

ssh_dir=/etc/ssh
state_dir=/run/server-admin
backup_root=/var/backups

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

reload_ssh() {
    local mode=$1 action=$2
    if [[ $mode == socket ]]; then
        if [[ $action == port ]]; then
            systemctl daemon-reload && systemctl restart ssh.socket || return 1
        fi
        # ssh.service может ожидать подключения через активный ssh.socket.
        if ! systemctl is-active --quiet ssh.service; then
            systemctl is-active --quiet ssh.socket
            return
        fi
    fi
    systemctl reload ssh.service
}

rollback_ssh() {
    local backup=$1 mode action unit
    [[ -f $state_dir/pending && $(<"$state_dir/pending") == "$backup" ]] || return 0
    read -r mode action unit < "$backup/transaction" || return 1
    if write_ssh_files "$backup" original && sshd -t && reload_ssh "$mode" "$action"; then
        rm -f -- "$state_dir/pending" || return 1
        printf 'Прежние настройки SSH восстановлены. Копия: %s\n' "$backup"
    else
        printf '%s\n' "Автоматическое восстановление не завершилось. Резервная копия: $backup/original" >&2
        return 1
    fi
}
