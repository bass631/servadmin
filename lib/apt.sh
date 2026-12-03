#!/usr/bin/env bash

upgrade_packages() {
    apt-get update && apt-get upgrade --with-new-pkgs
}

upgrade_system() {
    printf 'Полное обновление в рамках текущего выпуска может удалить конфликтующие пакеты.\n'
    apt-get update && apt-get dist-upgrade
}

clean_apt() {
    apt-get --simulate autoremove || return $?
    confirm 'Удалить перечисленные неиспользуемые пакеты и очистить кэш APT?' ||
        return "$operation_cancelled"
    apt-get autoremove && apt-get clean
}
