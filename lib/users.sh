#!/usr/bin/env bash

pick_user() {
    local default=${SUDO_USER:-root}
    read -r -p "Имя пользователя [$default]: " account || return "$operation_cancelled"
    account=${account:-$default}
    if [[ ! $account =~ ^[a-zA-Z_][a-zA-Z0-9_.-]*[$]?$ ]] || ! getent passwd "$account" >/dev/null; then
        error 'Пользователь не найден или имя недопустимо.'
        return 1
    fi
}

add_account() {
    local user method
    read -r -p 'Имя нового пользователя: ' user || return "$operation_cancelled"
    if [[ ! $user =~ ^[a-z_][a-z0-9_-]{0,30}$ ]] || getent passwd "$user" >/dev/null; then
        error 'Имя уже занято или недопустимо. Пример: operator.'
        return 1
    fi
    printf '1. Задать пароль\n2. Установить публичный SSH-ключ\n3. Оставить пароль заблокированным\n0. Отмена\n'
    read -r -p 'Выбор: ' method || return "$operation_cancelled"
    case $method in
        0) return "$operation_cancelled" ;;
        1|2|3) ;;
        *) error 'Неизвестный вариант.'; return 1 ;;
    esac
    adduser --disabled-password --gecos "" "$user" || return 1
    case $method in
        1) set_password "$user" ;;
        2) install_key "$user" ;;
    esac
    if (( $? != 0 )); then
        error "Пользователь $user создан. Настройку пароля или ключа нужно завершить отдельно."
        return 1
    fi
    if confirm "Добавить $user в группу sudo?"; then
        command -v sudo >/dev/null && getent group sudo >/dev/null || {
            error 'Для выдачи прав установите sudo и проверьте наличие группы sudo.'
            return 1
        }
        usermod -aG sudo -- "$user" || return 1
        printf 'Если sudo запрашивает пароль, выберите «6. Управление пользователями → 3. Изменить пароль пользователя».\n'
    fi
}

remove_account() {
    local user entry uid
    read -r -p 'Имя пользователя для удаления: ' user || return "$operation_cancelled"
    [[ -n $user ]] || return "$operation_cancelled"
    if [[ ! $user =~ ^[a-zA-Z_][a-zA-Z0-9_.-]*[$]?$ ]] ||
       ! entry=$(getent -s files passwd "$user"); then
        error 'Локальный пользователь не найден или имя недопустимо.'
        return 1
    fi
    IFS=: read -r _ _ uid _ <<< "$entry"
    if [[ $uid == 0 ]]; then
        error 'Удаление учётной записи с UID 0 запрещено.'
        return 1
    fi
    confirm "Удалить учётную запись $user? Домашний каталог сохранится." ||
        return "$operation_cancelled"
    userdel -- "$user"
}
