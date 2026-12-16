#!/bin/bash
set -euo pipefail
: "${PASSWORD:?A non-empty password is required}"
umask 077
mkdir -p /state /run/wx
if [[ ! -e /state/server.pem && ! -e /state/server.key ]]; then
    openssl req -x509 -newkey rsa:3072 -nodes -days 3650 \
        -keyout /state/server.key -out /state/server.pem -subj /CN=wechat-desktop
fi
install -d -m 700 -o 911 -g 911 /run/wx
install -m 600 -o 911 -g 911 /state/server.{pem,key} /run/wx/
umask 022
setpriv --reuid=911 --regid=911 --clear-groups python3 /opt/desktop/bridge.py &
exec /wechat-container-start
