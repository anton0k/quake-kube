#!/bin/sh
# Fetch the two original Linux installers as data. Never execute them.
set -eu

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    echo "Usage: $0 ASSET_DIRECTORY" >&2
    exit 2
fi

mkdir -p -- "$1"
CDPATH='' cd -- "$1"
partial=''
cleanup() {
    if [ -n "$partial" ]; then
        rm -f "$partial"
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

digest() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum
    else
        shasum -a 256
    fi
}

matches() {
    [ -f "$1" ] || return 1
    result=$(digest < "$1") || return 1
    [ "${result%% *}" = "$2" ]
}

fetch() {
    name=$1
    expected=$2
    if [ -L "$name" ] || { [ -e "$name" ] && [ ! -f "$name" ]; }; then
        echo "Expected a regular file at $PWD/$name" >&2
        exit 1
    fi
    if matches "$name" "$expected"; then
        echo "Verified existing $name"
        return
    fi

    for mirror in \
        https://ftp.fu-berlin.de/pc/games/idgames/idstuff/quake3/linux \
        https://ftp.gwdg.de/pub/misc/ftp.idsoftware.com/idstuff/quake3/linux \
        https://www.gamers.org/pub/idgames/idstuff/quake3/linux
    do
        echo "Fetching $mirror/$name"
        # Keep the temporary file on the same filesystem for atomic replacement.
        partial=$(mktemp "./.$name.XXXXXX")
        if curl -q --fail --silent --show-error --location --proto '=https' \
            --connect-timeout 10 --max-time 180 --max-filesize 52428800 \
            --output "$partial" "$mirror/$name"; then
            if matches "$partial" "$expected"; then
                chmod 0644 "$partial"
                mv -f "$partial" "$name"
                partial=''
                echo "Verified and installed $name"
                return
            fi
            echo "SHA-256 mismatch for $name from $mirror" >&2
        fi
        cleanup
        partial=''
    done
    echo "No mirror supplied a verified copy of $name" >&2
    exit 1
}

fetch linuxq3ademo-1.11-6.x86.gz.sh 64dee3f69b6e792d1da4fe0ac98fedc7eb1e37ea1027fb609a9fadd06150a4ec
fetch linuxq3apoint-1.32b-3.x86.run c36132c5556b35e01950f1e9c646235033a5130f87ad776ba2bc7becf4f4f186
