#!/usr/bin/env bash

stats() {
    local status=0 heading_color=36
    print_submenu_header 'Система и нагрузка' "$heading_color"
    hostname || status=1
    awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2}' /etc/os-release || status=1
    uname -srmo || status=1
    uptime || status=1
    [[ ! -e /run/reboot-required ]] || printf 'Требуется перезагрузка.\n'
    print_submenu_header 'CPU' "$heading_color"
    LC_ALL=C lscpu | awk -F: '$1 ~ /^(Architecture|CPU\(s\)|Model name|Thread\(s\) per core|Core\(s\) per socket|Socket\(s\))$/' || status=1
    vmstat 1 2 || status=1
    print_submenu_header 'Память и swap' "$heading_color"
    free -h || status=1
    print_submenu_header 'Диски, файловые системы и inode' "$heading_color"
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT || status=1
    df -hT -x tmpfs -x devtmpfs || status=1
    df -ih -x tmpfs -x devtmpfs || status=1
    print_submenu_header 'Сетевые адреса, маршруты и счётчики интерфейсов' "$heading_color"
    ip -brief address || status=1
    ip route show || status=1
    ip -6 route show || status=1
    ip -s link show || status=1
    print_submenu_header 'Слушающие TCP/UDP порты' "$heading_color"
    ss -lntup || status=1
    print_submenu_header '10 процессов с наибольшим средним % CPU' "$heading_color"
    ps -eo pid,user,pcpu,pmem,rss,comm --sort=-pcpu | sed -n '1,11p' || status=1
    print_submenu_header '10 процессов с наибольшим RSS (КиБ)' "$heading_color"
    ps -eo pid,user,pcpu,pmem,rss,comm --sort=-rss | sed -n '1,11p' || status=1
    print_submenu_header 'Вошедшие пользователи и проблемные сервисы' "$heading_color"
    who || status=1
    systemctl --failed --no-pager || status=1
    return "$status"
}
