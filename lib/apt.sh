#!/usr/bin/env bash

upgrade_packages() {
    apt-get update && apt-get -y upgrade --with-new-pkgs
}

upgrade_system() {
    printf 'Полное обновление в рамках текущего выпуска может удалить конфликтующие пакеты.\n'
    apt-get update && apt-get -y dist-upgrade
}

verify_automatic_updates() {
    local state=$1 config setting
    local -a expected=("UNATTENDED='$state'")
    config=$(apt-config shell UNATTENDED APT::Periodic::Unattended-Upgrade \
        PERIODIC APT::Periodic::Enable LISTS APT::Periodic::Update-Package-Lists \
        REBOOT Unattended-Upgrade::Automatic-Reboot) || return 1
    if [[ $state == 1 ]]; then
        expected+=("PERIODIC='1'" "LISTS='1'" "REBOOT='false'")
    fi
    for setting in "${expected[@]}"; do
        if ! grep -Fxq "$setting" <<< "$config"; then
            error "Действующая настройка APT не совпала с ожидаемой ($setting)."
            return 1
        fi
    done
}

configure_automatic_updates() (
    local state=$1 config=/etc/apt/apt.conf.d/99-servadmin-auto-upgrades
    local stage status
    exec 9>/run/lock/servadmin-apt-auto-upgrades.lock || return 1
    flock 9 || return 1
    if [[ -L $config || ( -e $config && ! -f $config ) ]]; then
        error "Ожидается обычный файл $config."
        return 1
    fi

    stage=$(mktemp -d "${config%/*}/.servadmin-auto-upgrades.XXXXXX") || return 1
    trap 'rm -rf -- "$stage"' EXIT
    if [[ -f $config ]]; then
        cp -p -- "$config" "$stage/original" || return 1
    fi
    if [[ $state == 1 ]]; then
        apt-get update && apt-get install unattended-upgrades || return $?
        cat > "$stage/candidate" <<'EOF' || return 1
APT::Periodic::Enable "1";
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
Unattended-Upgrade::Automatic-Reboot "false";
EOF
    else
        printf '%s\n' 'APT::Periodic::Unattended-Upgrade "0";' > "$stage/candidate" || return 1
    fi
    chmod 644 "$stage/candidate" && mv -Tf -- "$stage/candidate" "$config" || return 1

    if verify_automatic_updates "$state" &&
       { [[ $state == 0 ]] || systemctl enable --now apt-daily.timer apt-daily-upgrade.timer; }; then
        if [[ $state == 1 ]]; then
            log_server_status INFO 'Автоматические обновления APT включены.'
        else
            log_server_status INFO 'Автоматические обновления APT выключены.'
        fi
        return 0
    else
        status=$?
    fi

    if [[ -f $stage/original ]]; then
        mv -Tf -- "$stage/original" "$config"
    else
        rm -f -- "$config"
    fi
    if (( $? != 0 )); then
        error "Не удалось восстановить прежние настройки $config."
    else
        error "Прежние настройки $config восстановлены."
    fi
    return "$status"
)

clean_apt() {
    apt-get --simulate autoremove || return $?
    confirm 'Удалить перечисленные неиспользуемые пакеты и очистить кэш APT?' ||
        return "$operation_cancelled"
    apt-get autoremove && apt-get clean
}
