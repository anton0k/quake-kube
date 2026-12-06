#!/bin/sh
# Exercise the real checksum and file handling without contacting a mirror.
set -eu

cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
assets="$work/game files"
demo=linuxq3ademo-1.11-6.x86.gz.sh
point=linuxq3apoint-1.32b-3.x86.run
export PATH="$work:$PATH" requests="$work/requests"

# Replace only the expected hashes in a private copy. Each mock payload is
# the requested filename followed by a newline.
hash() {
    printf '%s\n' "$1" | sha256sum | cut -d ' ' -f 1
}
sed -e "s/64dee3f69b6e792d1da4fe0ac98fedc7eb1e37ea1027fb609a9fadd06150a4ec/$(hash "$demo")/g" \
    -e "s/c36132c5556b35e01950f1e9c646235033a5130f87ad776ba2bc7becf4f4f186/$(hash "$point")/g" \
    download-assets.sh > "$work/download.sh"

cat > "$work/curl" <<'MOCK'
#!/bin/sh
set -eu
while [ "$#" -gt 1 ]; do
    if [ "$1" = --output ]; then
        shift
        output=$1
    fi
    shift
done
url=$1
host=${url#https://}
printf '%s\n' "${host%%/*}" >> "$requests"
printf 'partial\n' > "$output"
[ "${offline:-0}" = 0 ] || exit 7
case "$url" in
    *fu-berlin.de/*linuxq3ademo*) exit 7 ;;
    *gwdg.de/*linuxq3ademo*) exit 0 ;; # Successful HTTP response, wrong hash.
esac
printf '%s\n' "${url##*/}" > "$output"
MOCK
chmod +x "$work/curl"

run() {
    sh "$work/download.sh" "$assets"
}

# A failed transfer and then a corrupt response must reach the third mirror.
run
printf '%s\n' ftp.fu-berlin.de ftp.gwdg.de www.gamers.org ftp.fu-berlin.de |
    cmp - "$requests"
printf '%s\n' "$demo" | cmp - "$assets/$demo"
printf '%s\n' "$point" | cmp - "$assets/$point"

# Verified files must work offline without even attempting a request.
export offline=1
: > "$requests"
run
test ! -s "$requests"

# A failed repair must leave the original file intact and no temporary files.
printf 'old\n' > "$assets/$point"
if run; then
    echo 'Expected failure when all mirrors are offline' >&2
    exit 1
fi
printf 'old\n' | cmp - "$assets/$point"
printf '%s\n' ftp.fu-berlin.de ftp.gwdg.de www.gamers.org | cmp - "$requests"
test "$(find "$assets" -print | wc -l)" -eq 3

# A later successful repair should download only the damaged file.
export offline=0
: > "$requests"
run
printf '%s\n' ftp.fu-berlin.de | cmp - "$requests"
printf '%s\n' "$point" | cmp - "$assets/$point"
echo 'Asset download tests passed'
