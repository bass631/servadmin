#!/usr/bin/env bash
set -euo pipefail

export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

default_repository='bass631/servadmin'
default_ref='develop'
install_dir=/opt/servadmin
bin_dir=/usr/local/bin
work_dir=''
link_dir=''
release_dir=''

usage() {
    printf 'Использование: sudo bash install.sh [OWNER/REPOSITORY [REF]]\n'
    printf 'По умолчанию: %s (%s). REF — ветка, тег или SHA коммита.\n' "$default_repository" "$default_ref"
}

fail() {
    printf 'Ошибка: %s\n' "$*" >&2
    exit 1
}

cleanup() {
    if [[ -n $link_dir ]]; then
        rm -rf -- "$link_dir"
    fi
    if [[ -n $work_dir ]]; then
        rm -rf -- "$work_dir"
    fi
    if [[ -n $release_dir && $(readlink -- "$bin_dir/servadmin" 2>/dev/null || true) != "$release_dir/servadmin" ]]; then
        rm -rf -- "$release_dir"
    fi
}

prepare_install_dir() {
    local directory=$1 mode
    [[ ! -L $directory ]] || fail "Путь $directory занят символической ссылкой."
    mkdir -p -- "$directory"
    mode=$(stat -c '%a' -- "$directory")
    if [[ ! -O $directory ]] || (( (8#$mode & 0022) != 0 )); then
        fail "Каталог $directory должен принадлежать root и быть доступен для записи только владельцу."
    fi
}

main() {
    local repository=${1:-$default_repository} ref=${2:-$default_ref} program link target url file
    if [[ ${1:-} == --help || ${1:-} == -h ]]; then
        usage
        return 0
    fi
    if (( $# > 2 )) || [[ -z $repository ]]; then
        usage >&2
        return 2
    fi
    [[ $repository =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*/[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]] ||
        fail 'Укажите репозиторий в формате OWNER/REPOSITORY.'
    [[ $ref =~ ^[a-zA-Z0-9_][a-zA-Z0-9_./-]*$ && $ref != *..* ]] ||
        fail 'Недопустимая ветка, тег или SHA коммита.'
    (( EUID == 0 )) || fail 'Запустите установщик через sudo или от root.'

    for program in curl tar flock readlink; do
        command -v "$program" >/dev/null || fail "Не найдена команда $program."
    done

    prepare_install_dir "$install_dir"
    prepare_install_dir "$install_dir/releases"
    mkdir -p -- "$bin_dir"
    exec 9>"$install_dir/install.lock"
    flock 9
    link=$bin_dir/servadmin
    if [[ -L $link ]]; then
        target=$(readlink -- "$link")
        [[ $target == "$install_dir/releases/"*/servadmin ]] ||
            fail "Путь $link занят другой символической ссылкой."
    elif [[ -e $link ]]; then
        fail "Путь $link уже занят."
    fi

    trap cleanup EXIT
    work_dir=$(mktemp -d "$install_dir/.install.XXXXXXXX")
    mkdir -- "$work_dir/repository"

    url="https://codeload.github.com/$repository/tar.gz/$ref"
    printf 'Скачиваю %s (%s)…\n' "$repository" "$ref"
    curl -q -fsSL --retry 3 --proto '=https' --proto-redir '=https' \
        --output "$work_dir/repository.tar.gz" "$url"
    tar -xzf "$work_dir/repository.tar.gz" -C "$work_dir/repository" \
        --strip-components=1 --no-same-owner --no-same-permissions

    for file in lib lib/ssh; do
        [[ -d $work_dir/repository/$file && ! -L $work_dir/repository/$file ]] ||
            fail "В архиве отсутствует обычный каталог $file."
    done
    for file in servadmin lib/{common,apt,password,authorized-keys,users,stats}.sh \
                lib/ssh/{runtime,transaction,port,password-auth,rollback}.sh lib/ssh/config.py; do
        [[ -f $work_dir/repository/$file && ! -L $work_dir/repository/$file ]] ||
            fail "Файл $file отсутствует в архиве или является символической ссылкой."
        if [[ $file != *.py ]]; then
            bash -n "$work_dir/repository/$file"
        fi
    done
    chmod +x -- "$work_dir/repository/servadmin"

    # Подготовьте релиз целиком перед переключением команды.
    release_dir="$install_dir/releases/${work_dir##*.}"
    mv -T -- "$work_dir/repository" "$release_dir"
    link_dir=$(mktemp -d "$bin_dir/.servadmin.XXXXXXXX")
    ln -s -- "$release_dir/servadmin" "$link_dir/servadmin"
    mv -Tf -- "$link_dir/servadmin" "$link"

    printf 'Установлено в %s. Для запуска: sudo servadmin\n' "$release_dir"
}

main "$@"
