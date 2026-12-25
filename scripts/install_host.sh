#!/bin/bash
# Keeps the host running on this PC: builds it from this checkout and starts it
# as the user service plainfix-host. It also installs the program "plainfix",
# which does all that the app does. Run it again after a change to either.
# The pair code and the repairs stay as they are, and Claude's work goes on.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
readonly UNIT=plainfix-host.service
readonly DATA=$HOME/.local/share/plainfix
readonly URL=http://127.0.0.1:8790/api/repairs

mkdir -p "$DATA" "$HOME/.config/systemd/user" "$HOME/.local/bin"
# build_into FOLDER TARGET: swapped in, not written over, for the old program may
# still run from these files. Not "dart compile": it refuses build hooks.
build_into() {
    dart build cli --target "$2" --output "build/$1"
    rm -rf "$DATA/$1.new"
    cp -R "build/$1/bundle" "$DATA/$1.new"
    rm -rf "${DATA:?}/$1"
    mv "$DATA/$1.new" "$DATA/$1"
}
build_into host bin/plainfix_host.dart
build_into cli bin/plainfix.dart
ln -sfn "$DATA/cli/bin/plainfix" "$HOME/.local/bin/plainfix"
install -m 644 "systemd/$UNIT" "$HOME/.config/systemd/user/$UNIT"
systemctl --user daemon-reload
systemctl --user enable --quiet "$UNIT"
systemctl --user restart "$UNIT"

# Without the code the host must say 401; anything else is not the host.
status=$(curl -s -o /dev/null -w '%{http_code}' --retry 20 --retry-connrefused \
    --retry-delay 1 --retry-max-time 20 "$URL" || true)
[[ $status == 401 ]] || {
    echo "$URL answers ${status:-nothing}, want 401: journalctl --user -u $UNIT -n 20" >&2
    exit 1
}
echo "the host is up on 127.0.0.1:8790; the code is in $DATA/code"
