#!/usr/bin/env bash

readonly operation_cancelled=125

error() { printf '%s\n' "$*" >&2; }

confirm() {
    local answer
    read -r -p "$1 [y/N] " answer && [[ $answer == [yY] ]]
}
