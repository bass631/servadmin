#!/usr/bin/env bash

stats() {
    printf '\n=== Система и нагрузка ===\n'
    hostname
    awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2}' /etc/os-release
    uname -srmo
    uptime
    [[ ! -e /run/reboot-required ]] || printf 'Требуется перезагрузка.\n'
    printf '\n=== CPU ===\n'
    LC_ALL=C lscpu | awk -F: '$1 ~ /^(Architecture|CPU\(s\)|Model name|Thread\(s\) per core|Core\(s\) per socket|Socket\(s\))$/'
    vmstat 1 2
    printf '\n=== Память и swap ===\n'
    free -h
    printf '\n=== Диски, файловые системы и inode ===\n'
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
    df -hT -x tmpfs -x devtmpfs
    df -ih -x tmpfs -x devtmpfs
    printf '\n=== Сетевые адреса, маршруты и счётчики интерфейсов ===\n'
    ip -brief address
    ip route show
    ip -6 route show
    ip -s link show
    printf '\n=== Слушающие TCP/UDP порты ===\n'
    ss -lntup
    printf '\n=== 10 процессов с наибольшим средним %% CPU ===\n'
    ps -eo pid,user,pcpu,pmem,rss,comm --sort=-pcpu | sed -n '1,11p'
    printf '\n=== 10 процессов с наибольшим RSS (КиБ) ===\n'
    ps -eo pid,user,pcpu,pmem,rss,comm --sort=-rss | sed -n '1,11p'
    printf '\n=== Вошедшие пользователи и проблемные сервисы ===\n'
    who
    systemctl --failed --no-pager
}
