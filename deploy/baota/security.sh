#!/usr/bin/env bash
# Offline operator tasks for the standard systemd service.
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"
etc=/etc/voxtower
envfile=$etc/node.env
data=/var/lib/voxtower
core=/opt/voxtower/voxtower-core
unit=/etc/systemd/system/voxtower.service
otp=$etc/admin.totp
master=$etc/master.key
[[ $EUID == 0 && -f $envfile && -s $etc/host.key && -x $core ]] || { echo 'Standard installation required'; exit 2; }
cmp -s voxtower-core "$core" || { echo 'Run update.sh first'; exit 2; }
exec 8>/run/voxtower-update.lock
flock -n 8 || exit 1
station=0
if grep -q -- '-station-dir /var/lib/voxtower' "$unit"; then station=1; fi
if [[ ${1:-} == otp-init && $station == 1 ]]; then
    "$core" -init-admin-totp "$otp"
    chown root:voxtower "$otp"; chmod 0640 "$otp"
    echo "Configure the private base32 seed from $otp in your authenticator, then run otp-on. Do not share it."
    exit
fi
case "${1:-}" in
  protect)
    [[ ${2:-} == --confirm ]] || { echo "Save current credentials privately before running protect --confirm."; exit 2; }
    if [[ ! -e $master ]]; then
        if grep -q '^VOX_MASTER_FILE=' "$envfile" || grep -qs '^VOX-SEALED-1:' "$etc/host.key" "$data/admin.key" "$data/password.txt"; then echo "Recover original master.key first"; exit 1; fi
        "$core" -init-master "$master"
    fi
    chown root:voxtower "$master"; chmod 0640 "$master"
    export VOX_MASTER_FILE=$master
    ;;
  otp-on) [[ $station == 1 && -s $otp ]] || exit 2 ;;
  otp-off) [[ $station == 1 ]] || exit 2 ;;
  *) echo "Usage: security.sh protect --confirm | otp-init | otp-on | otp-off"; exit 2 ;;
esac
running=0
if systemctl is-active --quiet voxtower; then running=1; fi
repair(){
    if ((station)); then chown voxtower:voxtower "$data/password.txt" "$data/admin.key"; chmod 0600 "$data/password.txt" "$data/admin.key"; fi
    chown root:voxtower "$etc/host.key"; chmod 0640 "$etc/host.key"
    if ((running)); then systemctl start voxtower; fi
}
systemctl stop voxtower
trap repair EXIT
temp=$(mktemp "$etc/env.XXXXXXXX")
case $1 in
  protect)
    sed '/^VOX_MASTER_FILE=/d' "$envfile" >"$temp"
    printf '\nVOX_MASTER_FILE=%s\n' "$master" >>"$temp"
    mv -fT "$temp" "$envfile"
    args=(-host-key-file "$etc/host.key")
    if ((station)); then args+=(-station-dir "$data"); fi
    "$core" -protect-secrets "${args[@]}"
    echo "Credentials sealed. Keep $master separately; it is NOT in scheduled backups." ;;
  otp-*)
    sed '/^VOX_ADMIN_TOTP_FILE=/d' "$envfile" >"$temp"
    if [[ $1 == otp-on ]]; then printf '\nVOX_ADMIN_TOTP_FILE=%s\n' "$otp" >>"$temp"; fi
    mv -fT "$temp" "$envfile" ;;
esac
trap - EXIT
repair
if ((running)); then
    for i in {1..12}; do
        if systemctl is-active --quiet voxtower && [[ $(curl -fsS --max-time 2 http://127.0.0.1:18987/healthz 2>/dev/null) == ok ]]; then echo 'Service ready'; exit; fi
        sleep 1
    done
    echo "Check journalctl -u voxtower" >&2; exit 1
fi
