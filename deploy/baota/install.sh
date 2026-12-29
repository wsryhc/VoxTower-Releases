#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
mode=station
check=0
if [[ ${1:-} == --check-package ]]; then check=1; shift; fi
case ${1:-} in
    --temporary) mode=temporary; shift ;;
    --station) shift ;;
esac
unit=voxtower.service
if [[ $mode == temporary ]]; then unit=voxtower-temporary.service; fi
domain=${1:-}
port=${2:-3478}
media=${3:-18988}
if [[ $# -gt 3 || ( $mode == temporary && $# -gt 2 ) ]]; then echo 'Unexpected arguments' >&2; exit 2; fi
if [[ $mode == station ]] && { [[ ! $media =~ ^[1-9][0-9]{3,4}$ || $media == "$port" ]] || ((media < 1024 || media > 65535)); }; then
    echo 'Select a free media UDP port different from STUN.' >&2
    exit 2
fi
if [[ ! $domain =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ || ${#domain} -gt 253 || ! $port =~ ^[1-9][0-9]{3,4}$ ]] || ((port < 1024 || port > 65535)); then
    echo 'Usage: sudo bash install.sh [--temporary|--station] voice.example.com [3478] [18988]' >&2
    exit 2
fi
for asset in voxtower-core "$unit" nginx.conf web/index.html web/voxtower.js; do
    test -s "$asset" || { echo "Missing $asset" >&2; exit 1; }
done
if ((check)); then echo "Package OK: $mode $unit"; exit 0; fi
if [[ $EUID != 0 || $(uname -s) != Linux || $(uname -m) != x86_64 || ! -d /run/systemd/system ]]; then
    echo 'Requires root and Linux x86_64 with systemd.' >&2
    exit 1
fi
if [[ -e /etc/voxtower/node.env || -e /etc/systemd/system/voxtower.service ]]; then
    echo 'Existing installation detected. Use update.sh instead.' >&2
    exit 1
fi
getent group voxtower >/dev/null || groupadd --system voxtower
id -u voxtower >/dev/null 2>&1 || useradd --system -g voxtower -M -d /opt/voxtower -s /usr/sbin/nologin voxtower
install -d -m 0755 /opt/voxtower /opt/voxtower/web
install -m 0755 voxtower-core /opt/voxtower/voxtower-core
install -m 0644 web/index.html web/voxtower.js /opt/voxtower/web/
install -m 0644 nginx.conf /opt/voxtower/nginx.conf
install -d -m 0750 -o root -g voxtower /etc/voxtower
install -d -m 0700 -o voxtower -g voxtower /var/lib/voxtower
if [[ ! -e /etc/voxtower/host.key ]]; then
    /opt/voxtower/voxtower-core -init-key -host-key-file /etc/voxtower/host.key
fi
chown root:voxtower /etc/voxtower/host.key
chmod 0640 /etc/voxtower/host.key
ip=
printf 'VOX_ORIGIN=https://%s\nVOX_STUN_PORT=%s\nVOX_MEDIA_PORT=%s\nVOX_MEDIA_IP=%s\n' "$domain" "$port" "$media" "$ip" >/etc/voxtower/node.env
install -m 0644 "$unit" /etc/systemd/system/voxtower.service
systemctl daemon-reload
systemctl enable voxtower.service
systemctl restart voxtower.service
echo "Boot: $(systemctl is-enabled voxtower.service)"
sleep 1
systemctl is-active --quiet voxtower.service || { echo 'Check journalctl -u voxtower.service -n 30' >&2; exit 1; }
if [[ $mode == temporary ]]; then
    echo "Temporary coordinator ready on 127.0.0.1:18987. Allow UDP $port (STUN)."
    echo 'Configure Nginx as described in README.md. Keep /etc/voxtower/host.key private.'
    exit 0
fi
echo "Ready on 127.0.0.1:18987. Allow UDP $port (STUN) and $media (voice). Reload Nginx for https://$domain as described in README.md."
echo 'Station credentials: /var/lib/voxtower/password.txt and /var/lib/voxtower/admin.key. Never share admin.key.'
