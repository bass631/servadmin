#!/usr/bin/env bash

error() { printf '%s\n' "$*" >&2; }

confirm() {
    local answer
    read -r -p "$1 [y/N] " answer && [[ $answer == [yY] ]]
}
