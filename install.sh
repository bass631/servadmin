#!/usr/bin/env bash
set -Eeuo pipefail

export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

default_repository='bass631/servadmin'
default_ref='develop'
install_dir=/opt/servadmin
bin_dir=/usr/local/bin
work_dir=''
link_dir=''
release_dir=''
previous_release=''

log() {
    local level=$1 message=$2 symbol=${3:-} level_color='' symbol_color='' reset=''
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

    printf '%s[%s]%s ' "$level_color" "$level" "$reset" >&2
    if [[ -n $symbol ]]; then
        printf '%s%s%s ' "$symbol_color" "$symbol" "$reset" >&2
    fi
    printf '%s\n' "$message" >&2
}

usage() {
    printf 'Использование: sudo bash install.sh [OWNER/REPOSITORY [REF]]\n'
    printf 'По умолчанию: %s (%s). REF — ветка, тег или SHA коммита.\n' "$default_repository" "$default_ref"
    printf 'Дополнительные команды: --update [REF], --uninstall.\n'
}

fail() {
    log ERROR "$1" '✗'
    if [[ -n $previous_release ]]; then
        log WARN 'Предыдущая версия servadmin остаётся активной.'
    fi
    exit "${2:-1}"
}

cleanup() {
    trap - ERR
    if [[ -n $link_dir ]]; then
        rm -rf -- "$link_dir" || log WARN "Не удалось очистить каталог $link_dir."
    fi
    if [[ -n $work_dir ]]; then
        rm -rf -- "$work_dir" || log WARN "Не удалось очистить каталог $work_dir."
    fi
    if [[ -n $release_dir && $(readlink -- "$bin_dir/servadmin" 2>/dev/null || true) != "$release_dir/servadmin" ]]; then
        rm -rf -- "$release_dir" || log WARN "Не удалось удалить незавершённый релиз $release_dir."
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

managed_release() {
    local directory=$1
    [[ $directory == "$install_dir/releases/"* &&
       ${directory#"$install_dir/releases/"} =~ ^[a-zA-Z0-9]{8}$ ]]
}

confirm() {
    local answer
    printf '%s [y/N] ' "$1" >&2
    if ! read -r answer; then
        printf '\n' >&2
        return 1
    fi
    [[ -t 0 ]] || printf '\n' >&2
    case $answer in
        y|Y|yes|YES|да|Да|ДА) return 0 ;;
        *) return 1 ;;
    esac
}

uninstall_releases() {
    local link=$1 target=$2 directory
    local -a releases=()
    for directory in "$install_dir"/releases/*; do
        managed_release "$directory" || continue
        [[ -d $directory && ! -L $directory && -f $directory/servadmin ]] || continue
        releases+=("$directory")
    done
    if [[ -z $target && ${#releases[@]} == 0 ]]; then
        log INFO 'servadmin уже удалён.' '✓'
        return 0
    fi
    if ! confirm 'Удалить команду servadmin и все установленные релизы?'; then
        log WARN 'Удаление отменено.'
        return 0
    fi

    if [[ -n $target ]]; then
        log INFO "Удаляю команду $link."
        rm -- "$link"
    fi

    for directory in "${releases[@]}"; do
        log INFO "Удаляю релиз ${directory##*/}."
        rm -rf -- "$directory"
    done
    log INFO 'servadmin удалён.' '✓'
}

validate_release_file() {
    local directory=$1 file=$2
    [[ -f $directory/$file && ! -L $directory/$file ]] ||
        fail "Файл $file отсутствует в архиве или является символической ссылкой."
    if [[ $file != *.py ]]; then
        bash -n "$directory/$file"
    fi
}

validate_release_archive() {
    local directory=$1 file
    for file in lib lib/ssh; do
        [[ -d $directory/$file && ! -L $directory/$file ]] ||
            fail "В архиве отсутствует обычный каталог $file."
    done
    for file in install.sh servadmin lib/{common,apt,password,authorized-keys,users,stats}.sh \
                lib/ssh/{runtime,transaction,port,password-auth,rollback}.sh lib/ssh/config.py; do
        validate_release_file "$directory" "$file"
    done
    if grep -Fq 'source "$lib_dir/menu.sh"' "$directory/servadmin"; then
        validate_release_file "$directory" lib/menu.sh
        if grep -Fq 'source "$lib_dir/ssh-keypair.sh"' "$directory/lib/menu.sh"; then
            validate_release_file "$directory" lib/ssh-keypair.sh
            validate_release_file "$directory" lib/ssh/remove-remote-key.sh
        fi
        if grep -Fq 'source "$ssh_lib/root-login.sh"' "$directory/lib/menu.sh"; then
            validate_release_file "$directory" lib/ssh/root-login.sh
        fi
    fi
}

install_release() {
    local repository=$1 ref=$2 link=$3 installed_dir=$4 installed_ref=$5
    local url stage diff_status
    [[ $repository =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*/[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]] ||
        fail 'Укажите репозиторий в формате OWNER/REPOSITORY.'
    [[ $ref =~ ^[a-zA-Z0-9_][a-zA-Z0-9_./-]*$ && $ref != *..* ]] ||
        fail 'Недопустимая ветка, тег или SHA коммита.'
    log INFO "Готовлю установку $repository ($ref)."
    stage='подготовка временного каталога'
    trap cleanup EXIT
    work_dir=$(mktemp -d "$install_dir/.install.XXXXXXXX")
    mkdir -- "$work_dir/repository"

    url="https://codeload.github.com/$repository/tar.gz/$ref"
    stage='скачивание архива'
    log INFO 'Скачиваю архив репозитория.'
    curl -q -fsSL --retry 3 --proto '=https' --proto-redir '=https' \
        --output "$work_dir/repository.tar.gz" "$url"
    stage='распаковка архива'
    log INFO 'Распаковываю архив.'
    tar -xzf "$work_dir/repository.tar.gz" -C "$work_dir/repository" \
        --strip-components=1 --no-same-owner --no-same-permissions

    stage='проверка файлов'
    log INFO 'Проверяю файлы установщика и модули.'
    validate_release_archive "$work_dir/repository"
    chmod +x -- "$work_dir/repository/servadmin"

    if [[ -n $installed_dir ]]; then
        stage='сравнение релизов'
        log INFO 'Сравниваю архив с установленным релизом.'
        if [[ -d $installed_dir ]]; then
            if diff -qr --no-dereference --exclude=.servadmin-source -- \
                "$installed_dir" "$work_dir/repository" >/dev/null; then
                if [[ $ref == "$installed_ref" ]]; then
                    log INFO 'Уже установлена актуальная версия.' '✓'
                    return 0
                fi
                log INFO "Файлы совпадают. Источник обновлений изменится с $installed_ref на $ref."
            else
                diff_status=$?
                (( diff_status == 1 )) || fail 'Не удалось сравнить релизы.' "$diff_status"
                log INFO "Доступно обновление из $repository ($ref)."
            fi
        else
            log INFO "Доступен архив для восстановления из $repository ($ref)."
        fi
        if ! confirm 'Установить обновление?'; then
            log WARN 'Обновление отменено.'
            return 0
        fi
    fi

    printf '%s %s\n' "$repository" "$ref" > "$work_dir/source"
    mv -Tf -- "$work_dir/source" "$work_dir/repository/.servadmin-source"

    stage='установка команды servadmin'
    log INFO 'Устанавливаю команду servadmin.'
    release_dir="$install_dir/releases/${work_dir##*.}"
    mv -T -- "$work_dir/repository" "$release_dir"
    link_dir=$(mktemp -d "$bin_dir/.servadmin.XXXXXXXX")
    ln -s -- "$release_dir/servadmin" "$link_dir/servadmin"
    mv -Tf -- "$link_dir/servadmin" "$link"

    previous_release=''
    log INFO "Установлено в $release_dir." '✓'
    if ! "$link" info; then
        log WARN 'Не удалось вывести справку. Откройте меню командой sudo servadmin.'
    fi
}

main() {
    local operation=install repository=$default_repository ref=$default_ref requested_ref=''
    local installed_dir='' installed_ref=''
    local program link=$bin_dir/servadmin target='' source_file stage='подготовка каталогов' status
    case ${1:-} in
        -h|--help) usage; return 0 ;;
        --update)
            shift
            operation=update
            (( $# <= 1 )) || fail 'Для обновления можно указать одну ветку, тег или SHA.' 2
            requested_ref=${1:-}
            ;;
        --uninstall)
            shift
            operation=uninstall
            (( $# == 0 )) || fail 'Удаление запускается без аргументов.' 2
            ;;
        *)
            (( $# <= 2 )) || fail 'Укажите не более двух аргументов: репозиторий и версию.' 2
            repository=${1:-$repository}
            ref=${2:-$ref}
            ;;
    esac
    (( EUID == 0 )) || fail 'Запустите команду через sudo или от root.'

    local -a required=(flock readlink)
    if [[ $operation != uninstall ]]; then
        required+=(curl tar)
    fi
    if [[ $operation == update ]]; then
        required+=(diff)
    fi
    for program in "${required[@]}"; do
        command -v "$program" >/dev/null || fail "Не найдена команда $program."
    done

    trap '
        status=$?
        if (( BASH_SUBSHELL == 0 )); then
            fail "Этап «$stage» завершился ошибкой (код $status)." "$status"
        fi
    ' ERR
    if [[ $operation == uninstall && ! -e $install_dir && ! -L $install_dir &&
          ! -e $link && ! -L $link ]]; then
        log INFO 'servadmin уже удалён.' '✓'
        return 0
    fi
    prepare_install_dir "$install_dir"
    prepare_install_dir "$install_dir/releases"
    if [[ $operation != uninstall ]]; then
        mkdir -p -- "$bin_dir"
    fi
    exec 9>"$install_dir/install.lock"
    flock 9
    if [[ -L $link ]]; then
        target=$(readlink -- "$link")
        [[ $target == */servadmin && ! -L ${target%/*} ]] && managed_release "${target%/*}" ||
            fail "Путь $link занят другой символической ссылкой."
    elif [[ -e $link ]]; then
        fail "Путь $link уже занят."
    fi

    if [[ $operation == uninstall ]]; then
        stage='удаление servadmin'
        uninstall_releases "$link" "$target"
        return
    fi
    if [[ -n $target ]]; then
        if [[ -x $target ]]; then
            previous_release=$target
        else
            log WARN 'Текущая ссылка servadmin ведёт на недоступный релиз.'
        fi
    fi
    if [[ $operation == update ]]; then
        [[ -n $target ]] || fail 'Сначала установите servadmin через install.sh.'
        installed_dir=${target%/*}
        source_file=$installed_dir/.servadmin-source
        if [[ -f $source_file && ! -L $source_file ]]; then
            read -r repository ref < "$source_file" || fail 'Не удалось прочитать источник установленного релиза.'
        fi
        installed_ref=$ref
        ref=${requested_ref:-$ref}
    fi
    install_release "$repository" "$ref" "$link" "$installed_dir" "$installed_ref"
}

main "$@"
