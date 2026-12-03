#!/usr/bin/env bash

stats() {
    local status=0
    printf '\n=== Система и нагрузка ===\n'
    hostname || status=1
    awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2}' /etc/os-release || status=1
    uname -srmo || status=1
    uptime || status=1
    [[ ! -e /run/reboot-required ]] || printf 'Требуется перезагрузка.\n'
    printf '\n=== CPU ===\n'
    LC_ALL=C lscpu | awk -F: '$1 ~ /^(Architecture|CPU\(s\)|Model name|Thread\(s\) per core|Core\(s\) per socket|Socket\(s\))$/' || status=1
    vmstat 1 2 || status=1
    printf '\n=== Память и swap ===\n'
    free -h || status=1
    printf '\n=== Диски, файловые системы и inode ===\n'
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT || status=1
    df -hT -x tmpfs -x devtmpfs || status=1
    df -ih -x tmpfs -x devtmpfs || status=1
    printf '\n=== Сетевые адреса, маршруты и счётчики интерфейсов ===\n'
    ip -brief address || status=1
    ip route show || status=1
    ip -6 route show || status=1
    ip -s link show || status=1
    printf '\n=== Слушающие TCP/UDP порты ===\n'
    ss -lntup || status=1
    printf '\n=== 10 процессов с наибольшим средним %% CPU ===\n'
    ps -eo pid,user,pcpu,pmem,rss,comm --sort=-pcpu | sed -n '1,11p' || status=1
    printf '\n=== 10 процессов с наибольшим RSS (КиБ) ===\n'
    ps -eo pid,user,pcpu,pmem,rss,comm --sort=-rss | sed -n '1,11p' || status=1
    printf '\n=== Вошедшие пользователи и проблемные сервисы ===\n'
    who || status=1
    systemctl --failed --no-pager || status=1
    return "$status"
}
