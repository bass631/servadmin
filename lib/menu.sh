#!/usr/bin/env bash

ssh_lib=$lib_dir/ssh

source "$lib_dir/apt.sh" &&
source "$lib_dir/password.sh" &&
source "$lib_dir/authorized-keys.sh" &&
source "$lib_dir/ssh-keypair.sh" &&
source "$lib_dir/users.sh" &&
source "$lib_dir/fail2ban.sh" &&
source "$lib_dir/system-settings.sh" &&
source "$lib_dir/stats.sh" &&
source "$ssh_lib/runtime.sh" &&
source "$ssh_lib/transaction.sh" &&
source "$ssh_lib/port.sh" &&
source "$ssh_lib/password-auth.sh" &&
source "$ssh_lib/root-login.sh" || return 1

log_server_status() {
    local level=$1 message=$2 symbol=${3:-}
    local level_color='' symbol_color='' reset=''
    if [[ -t 2 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]]; then
        reset=$'\033[0m'
        case $level in
            INFO) level_color=$'\033[36m' ;;
            WARN) level_color=$'\033[33m' ;;
            ERROR) level_color=$'\033[31m' ;;
        esac
        case $symbol in
            '✓') symbol_color=$'\033[32m' ;;
            '✗') symbol_color=$'\033[31m' ;;
        esac
    fi

    printf '%s %s[%s]%s ' "$(date '+%F %T %z')" "$level_color" "$level" "$reset" >&2
    if [[ -n $symbol ]]; then
        printf '%s%s%s ' "$symbol_color" "$symbol" "$reset" >&2
    fi
    printf '%s\n' "$message" >&2
}

run_server_operation() {
    local check_reboot=0
    if [[ $1 == --check-reboot ]]; then
        check_reboot=1
        shift
    fi
    local operation=$1 status=0
    shift
    log_server_status INFO "Начало: $operation."
    "$@" || status=$?
    case $status in
        0)
            log_server_status INFO "Завершено: $operation." '✓'
            if (( check_reboot )) && server_reboot_required; then
                reboot_required_menu
            fi
            ;;
        "$operation_cancelled"|130) log_server_status WARN "Отменено: $operation." ;;
        *) log_server_status ERROR "Ошибка: $operation (код $status)." '✗' ;;
    esac
}

reboot_required_menu() {
    local choice
    print_submenu_header 'Требуется перезагрузка сервера'
    while true; do
        printf '1. Перезагрузить сейчас\n0. Отложить\n'
        read -r -p 'Выбор [0]: ' choice || return 0
        case $choice in
            1) run_server_operation 'запрос на перезагрузку сервера' request_server_reboot; return 0 ;;
            0|'') return 0 ;;
            *) error 'Введите 1 или 0.' ;;
        esac
    done
}

automatic_updates_menu() {
    local choice
    while true; do
        print_submenu_header 'Автоматическое обновление системы'
        show_automatic_updates_status
        printf '1. Включить\n2. Отключить\n0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'включение автоматических обновлений' configure_automatic_updates 1 ;;
            2) run_server_operation 'выключение автоматических обновлений' configure_automatic_updates 0 ;;
            0) return 0 ;;
            *) error 'Введите 1, 2 или 0.'; continue ;;
        esac
        return 0
    done
}

system_update_menu() {
    local choice
    while true; do
        print_submenu_header 'Обновление системы'
        printf '1. Обновить список и пакеты APT\n'
        printf '2. Полное обновление текущего выпуска\n'
        printf '3. Автоматическое обновление системы\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation --check-reboot 'обновление пакетов APT' upgrade_packages ;;
            2) run_server_operation --check-reboot 'полное обновление системы' upgrade_system ;;
            3) automatic_updates_menu ;;
            0) return 0 ;;
            *) error 'Введите 1, 2, 3 или 0.'; continue ;;
        esac
        return 0
    done
}

system_cleanup_menu() {
    local choice
    while true; do
        print_submenu_header 'Очистка системы'
        printf '1. Очистить неиспользуемые пакеты и кэш APT\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'очистка APT' clean_apt ;;
            0) return 0 ;;
            *) error 'Введите 1 или 0.'; continue ;;
        esac
        return 0
    done
}

ssh_password_menu() {
    local choice
    while true; do
        print_submenu_header 'Парольный вход по SSH для всех пользователей'
        printf '1. Отключить\n2. Включить\n0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'отключение парольного входа по SSH' change_ssh_password_auth no ;;
            2) run_server_operation 'включение парольного входа по SSH' change_ssh_password_auth yes ;;
            0) return "$operation_cancelled" ;;
            *) error 'Введите 1, 2 или 0.'; continue ;;
        esac
        return 0
    done
}

ssh_root_login_menu() {
    local choice mode current
    while true; do
        print_submenu_header 'Вход root по SSH (PermitRootLogin)'
        current=$(ssh_root_login_mode 2>/dev/null) || current='не удалось определить'
        printf 'Глобальное значение PermitRootLogin: %s\n' "$current"
        printf '1. Запретить вход root [no]\n'
        printf '2. Запретить вход root по паролю [prohibit-password]\n'
        printf '3. Разрешить вход root согласно правилам SSH [yes]\n'
        printf '4. Разрешить root только ключ с командой [forced-commands-only]\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) mode=no ;;
            2) mode=prohibit-password ;;
            3) mode=yes ;;
            4) mode=forced-commands-only ;;
            0) return "$operation_cancelled" ;;
            *) error 'Введите номер от 1 до 4 или 0.'; continue ;;
        esac
        run_server_operation "настройка входа root по SSH ($mode)" change_ssh_root_login "$mode"
        return 0
    done
}

ssh_authentication_menu() {
    local choice
    while true; do
        print_submenu_header 'Аутентификация'
        printf '1. Парольный вход по SSH для всех пользователей\n'
        printf '2. Вход root по SSH\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) ssh_password_menu || continue ;;
            2) ssh_root_login_menu || continue ;;
            0) return 0 ;;
            *) error 'Введите 1, 2 или 0.'; continue ;;
        esac
        return 0
    done
}

ssh_key_menu() {
    local choice
    while true; do
        print_submenu_header 'Управление SSH-ключами'
        printf '1. Установить публичный ключ на этот сервер\n'
        printf '2. Удалить публичный ключ с этого сервера\n'
        printf '3. Сгенерировать пару SSH-ключей на этом сервере\n'
        printf '4. Установить ключ этого сервера на удалённый сервер\n'
        printf '5. Удалить ключ этого сервера с удалённого сервера\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'установка SSH-ключа' install_user_key ;;
            2) run_server_operation 'удаление SSH-ключа' remove_user_key ;;
            3) run_server_operation 'генерация пары SSH-ключей' generate_user_ssh_keypair ;;
            4) run_server_operation 'установка SSH-ключа на удалённый сервер' manage_remote_ssh_key install ;;
            5) run_server_operation 'удаление SSH-ключа с удалённого сервера' manage_remote_ssh_key remove ;;
            0) return 0 ;;
            *) error 'Введите номер от 1 до 5 или 0.'; continue ;;
        esac
        return 0
    done
}

users_menu() {
    local choice
    while true; do
        print_submenu_header 'Управление пользователями'
        printf '1. Добавить\n'
        printf '2. Удалить\n'
        printf '3. Изменить пароль\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'добавление пользователя' add_account ;;
            2) run_server_operation 'удаление пользователя' remove_account ;;
            3) run_server_operation 'смена пароля' change_user_password ;;
            0) return 0 ;;
            *) error 'Введите 1, 2, 3 или 0.'; continue ;;
        esac
        return 0
    done
}

fail2ban_menu() {
    local choice
    while true; do
        print_submenu_header 'Настройка Fail2Ban'
        printf '1. Включить\n2. Отключить\n3. Статус\n0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'включение Fail2Ban' enable_fail2ban ;;
            2) run_server_operation 'отключение Fail2Ban' disable_fail2ban ;;
            3) run_server_operation 'проверка статуса Fail2Ban' show_fail2ban_status ;;
            0) return 0 ;;
            *) error 'Введите 1, 2, 3 или 0.'; continue ;;
        esac
        return 0
    done
}

system_settings_menu() {
    local choice
    while true; do
        print_submenu_header 'Системные настройки'
        printf '1. Установить часовой пояс\n'
        printf '2. Установить имя хоста\n'
        printf '3. Перезагрузить сервер\n'
        printf '0. Назад\n'
        read -r -p 'Выбор: ' choice || return 0
        case $choice in
            1) run_server_operation 'установка часового пояса' set_server_timezone ;;
            2) run_server_operation 'установка имени хоста' set_server_hostname ;;
            3) run_server_operation 'запрос на перезагрузку сервера' reboot_server ;;
            0) return 0 ;;
            *) error 'Введите 1, 2, 3 или 0.'; continue ;;
        esac
        return 0
    done
}

server_menu() {
    local choice selection command
    local server_reboot_requested=0
    local -a selections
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
        print_servadmin_header
        printf '1. Обновление системы\n'
        printf '2. Очистка системы\n'
        printf '3. Управление SSH-ключами\n'
        printf '4. Изменить порт SSH\n'
        printf '5. Управление пользователями\n'
        printf '6. Аутентификация\n'
        printf '7. Настройка Fail2Ban\n'
        printf '8. Системные настройки\n'
        printf '9. Статистика сервера\n'
        printf '0. Выход\n'
        read -r -p 'Выбор (один номер или несколько через запятую): ' choice || return 0
        choice=${choice//[[:blank:]]/}
        [[ $choice != 0 ]] || return 0
        if [[ ! $choice =~ ^[1-9](,[1-9])*$ ]]; then
            error 'Введите номера из основного меню через запятую, например 1, 5, 9. Для выхода введите 0 отдельно.'
            continue
        fi

        IFS=, read -r -a selections <<< "$choice"
        for selection in "${selections[@]}"; do
            case $selection in
                1) system_update_menu ;;
                2) system_cleanup_menu ;;
                3) ssh_key_menu ;;
                4) run_server_operation 'смена SSH-порта' change_ssh_port ;;
                5) users_menu ;;
                6) ssh_authentication_menu ;;
                7) fail2ban_menu ;;
                8) system_settings_menu ;;
                9) run_server_operation 'сбор статистики сервера' stats ;;
            esac
            if (( server_reboot_requested )); then
                return 0
            fi
        done
    done
}
