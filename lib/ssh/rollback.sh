#!/usr/bin/env bash
set -uo pipefail

export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C
umask 077

(( EUID == 0 )) || exit 1
backup=$(dirname -- "${BASH_SOURCE[0]}") || exit 1
[[ $backup =~ ^/var/backups/server-admin-ssh\.[a-zA-Z0-9]+$ ]] || exit 1
source "$backup/runtime.sh" || exit 1
exec 8>"$state_dir/lock" || exit 1
flock 8 && rollback_ssh "$backup"
