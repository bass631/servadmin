#!/usr/bin/env bash
set -euo pipefail
umask 077

wanted=${1:-}
[[ $wanted =~ ^SHA256:[a-zA-Z0-9+/]+$ ]] || exit 1
cd -- "$HOME"
[[ ! -L .ssh ]] || { printf '%s\n' 'Каталог ~/.ssh является символической ссылкой.' >&2; exit 1; }
if [[ ! -e .ssh ]]; then
    printf 'Ключ %s отсутствует.\n' "$wanted"
    exit 0
fi

cd -- .ssh
exec 9<.
flock 9
file=authorized_keys
[[ ! -L $file && ( ! -e $file || -f $file ) ]] ||
    { printf '%s\n' 'Ожидается обычный файл ~/.ssh/authorized_keys.' >&2; exit 1; }
if [[ ! -s $file ]]; then
    printf 'Ключ %s отсутствует.\n' "$wanted"
    exit 0
fi
command -v ssh-keygen >/dev/null || { printf '%s\n' 'Не найдена команда ssh-keygen.' >&2; exit 1; }

snapshot=$(mktemp .authorized_keys.XXXXXX)
temporary=''
trap 'rm -f -- "$snapshot" "$temporary"' EXIT
cat -- "$file" > "$snapshot"
deletions=()
line_number=0
while IFS= read -r line || [[ -n $line ]]; do
    ((++line_number))
    [[ ! $line =~ ^[[:space:]]*(#|$) ]] || continue
    info=$(printf '%s\n' "$line" | ssh-keygen -l -E sha256 -f /dev/stdin 2>/dev/null) || continue
    read -r _ fingerprint _ <<< "$info"
    if [[ $fingerprint == "$wanted" ]]; then
        deletions+=(-e "${line_number}d")
    fi
done < "$snapshot"

if (( ${#deletions[@]} == 0 )); then
    printf 'Ключ %s отсутствует.\n' "$wanted"
    exit 0
fi
temporary=$(mktemp .authorized_keys.XXXXXX)
sed "${deletions[@]}" -- "$snapshot" > "$temporary"
if [[ -L $file || ! -f $file ]] || ! cmp -s -- "$snapshot" "$file"; then
    printf '%s\n' 'Файл authorized_keys изменился. Повторите операцию.' >&2
    exit 1
fi
mv -Tf -- "$temporary" "$file"
printf 'Удалён ключ %s.\n' "$wanted"
