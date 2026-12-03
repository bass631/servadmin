#!/usr/bin/env bash

upgrade_packages() {
    apt-get update && apt-get upgrade --with-new-pkgs
}

upgrade_system() {
    printf 'Полное обновление в рамках текущего выпуска может удалить конфликтующие пакеты.\n'
    apt-get update && apt-get dist-upgrade
}

clean_apt() {
    apt-get --simulate autoremove || return 1
    if confirm 'Удалить перечисленные неиспользуемые пакеты и очистить кэш APT?'; then
        apt-get autoremove && apt-get clean
    fi
}
