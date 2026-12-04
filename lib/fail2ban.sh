#!/usr/bin/env bash

show_fail2ban_status() {
    local service_status
    service_status=$(systemctl show --property=LoadState,ActiveState,UnitFileState fail2ban.service) ||
        return $?
    printf '%s\n' "$service_status"
    if grep -Fxq 'ActiveState=active' <<< "$service_status"; then
        fail2ban-client status
    fi
}

enable_fail2ban() {
    local attempt
    if ! command -v fail2ban-client >/dev/null; then
        apt-get update && apt-get install fail2ban || return $?
    fi
    fail2ban-client -t || return $?
    systemctl enable --now fail2ban.service || return $?
    systemctl is-enabled --quiet fail2ban.service || return $?

    for ((attempt=0; attempt<5; attempt++)); do
        if systemctl is-active --quiet fail2ban.service && fail2ban-client ping >/dev/null 2>&1; then
            log_server_status INFO 'Fail2Ban запущен, автозапуск включён.'
            return 0
        fi
        sleep 1
    done
    error 'Fail2Ban не ответил на проверку после запуска.'
    return 1
}

disable_fail2ban() {
    local load_state active_state startup_state status=0
    load_state=$(systemctl show --property=LoadState --value fail2ban.service) || status=$?
    if [[ $load_state == not-found ]]; then
        log_server_status INFO 'Служба Fail2Ban отсутствует.'
        return 0
    fi
    (( status == 0 )) || return "$status"

    if [[ $load_state == masked ]]; then
        systemctl stop fail2ban.service || return $?
    else
        systemctl disable --now fail2ban.service || return $?
    fi
    active_state=$(systemctl show --property=ActiveState --value fail2ban.service) || return $?
    startup_state=$(systemctl show --property=UnitFileState --value fail2ban.service) || return $?
    if [[ $active_state != inactive || $startup_state == enabled || $startup_state == enabled-runtime ]]; then
        error 'Не удалось подтвердить остановку Fail2Ban и отключение автозапуска.'
        return 1
    fi
    log_server_status INFO 'Fail2Ban остановлен, автозапуск отключён.'
}
