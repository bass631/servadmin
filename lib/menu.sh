#!/usr/bin/env bash

ssh_lib=$lib_dir/ssh

source "$lib_dir/apt.sh" &&
source "$lib_dir/password.sh" &&
source "$lib_dir/authorized-keys.sh" &&
source "$lib_dir/users.sh" &&
source "$lib_dir/stats.sh" &&
source "$ssh_lib/runtime.sh" &&
source "$ssh_lib/transaction.sh" &&
source "$ssh_lib/port.sh" &&
source "$ssh_lib/password-auth.sh" || return 1

server_menu() {
    local choice account command
    [[ -r /etc/os-release ]] || return 1
    . /etc/os-release
    case ${ID:-} in
        debian|ubuntu) ;;
        *) error 'Поддерживаются Debian и Ubuntu.'; return 1 ;;
    esac
    [[ -d /run/systemd/system ]] || { error 'Для работы нужен запущенный systemd.'; return 1; }
    [[ -t 0 ]] || { error 'Запустите скрипт в интерактивном терминале.'; return 1; }
    for command in apt-get flock ip ss systemctl systemd-run; do
        command -v "$command" >/dev/null || { error "Не найдена команда $command."; return 1; }
    done

    while true; do
        printf '\n=== servadmin — управление сервером ===\n'
        printf '1. Обновить список и пакеты APT\n'
        printf '2. Полное обновление текущего выпуска\n'
        printf '3. Очистить неиспользуемые пакеты и кэш APT\n'
        printf '4. Изменить порт SSH\n'
        printf '5. Изменить пароль пользователя\n'
        printf '6. Отключить вход в SSH по паролю\n'
        printf '7. Установить публичный SSH-ключ\n'
        printf '8. Добавить пользователя\n'
        printf '9. Показать статистику сервера\n'
        printf '0. Выход\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) upgrade_packages ;;
            2) upgrade_system ;;
            3) clean_apt ;;
            4) change_ssh_port ;;
            5) pick_user && set_password "$account" ;;
            6) disable_ssh_password_auth ;;
            7) pick_user && install_key "$account" ;;
            8) add_account ;;
            9) stats ;;
            0) return 0 ;;
            *) error 'Введите номер пункта меню.'; continue ;;
        esac
        if (( $? != 0 )); then
            error 'Операция завершилась с ошибкой. Проверьте сообщения выше.'
        fi
    done
}
