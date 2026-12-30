#!/usr/bin/env bash
# Run in the extracted Linux release directory. No backup endpoint on the web.
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"
[[ $EUID == 0 && $(uname -s) == Linux ]] || { echo "Linux root required"; exit 2; }
command -v flock >/dev/null
exec 8>/run/voxtower-update.lock
flock -n 8 || { echo "Another maintenance operation is running"; exit 1; }
data=/var/lib/voxtower
vault=/var/backups/voxtower
service=voxtower.service
core=./voxtower-core
[[ -f $core && ! -L $core ]] || exit 1
chmod u+x "$core"
case "${1:-}" in
  backup) [[ $# == 1 ]] || exit 2 ;;
  verify|restore)
    [[ ${2:-} =~ ^[a-zA-Z0-9._-]+$ && $2 != . && $2 != .. ]] || exit 2
    archive="$vault/$2/station.zip"
    [[ -f $archive && ! -L $archive ]] || { echo 'Missing station.zip'; exit 1; }
    "$core" -verify-backup "$archive"
    if [[ $1 == verify ]]; then exit; fi
    [[ ${3:-} == --confirm ]] || { echo 'Restore needs --confirm. Current data will be backed up first.'; exit 2; }
    ;;
  *) echo 'Usage: sudo bash backup.sh backup | verify ID | restore ID --confirm'; exit 2 ;;
esac
[[ -d $data && ! -L $data && ! -L $vault && -s /etc/voxtower/node.env && -s /etc/voxtower/host.key ]] || { echo 'Standard station installation required'; exit 1; }
grep -q -- '-station-dir /var/lib/voxtower' /etc/systemd/system/voxtower.service || { echo 'Standard station unit required'; exit 1; }
install -d -m 0700 "$vault"
work=$(mktemp -d /var/lib/.voxtower-maint.XXXXXXXX)
running=0
complete=0
cleanup(){
    local status=$?
    trap - EXIT
    if [[ -d $work/original && $complete == 0 ]]; then
        systemctl stop "$service" || true
        if [[ -d $data ]]; then mv -T "$data" "$work/failed"; fi
        mv -T "$work/original" "$data"
        echo "Original station data restored. Diagnostic directory: $work" >&2
    fi
    if [[ $running == 1 && $complete == 0 ]]; then systemctl start "$service"; fi
    rmdir "$work" 2>/dev/null || true
    exit "$status"
}
trap cleanup EXIT
if [[ $1 == restore ]]; then
    "$core" -restore "$archive" -station-dir "$work/new"
    chown -R voxtower:voxtower "$work/new"
fi
if systemctl is-active --quiet "$service"; then
    running=1
    systemctl stop "$service"
fi
backup=$(mktemp -d "$vault/$(date -u +%Y%m%d-%H%M%S)-XXXXXXXX")
install -m 0600 /etc/voxtower/node.env /etc/voxtower/host.key /etc/systemd/system/voxtower.service "$backup/"
if "$core" -backup "$backup/station.zip" -station-dir "$data"; then
    echo "Backup ID: ${backup##*/} ($backup)"
elif [[ $1 == restore ]]; then
    # A corrupt live database must not prevent disaster recovery. Keep the
    # original folder on the same filesystem instead of replacing it in place.
    echo "Could not snapshot current data. Original directory will be retained at $work/original" >&2
else
    echo 'Backup failed. No verified station archive was created.' >&2
    exit 1
fi
if [[ $1 == restore ]]; then
    mv -T "$data" "$work/original"
    mv -T "$work/new" "$data"
fi
if [[ $running == 1 ]]; then
    systemctl start "$service"
    for i in {1..12}; do
        if systemctl is-active --quiet "$service" && [[ $(curl -fsS --max-time 2 http://127.0.0.1:18987/healthz 2>/dev/null) == ok ]]; then complete=1; break; fi
        sleep 1
    done
    [[ $complete == 1 ]] || { echo "Health check failed" >&2; exit 1; }
else
    complete=1
fi
if [[ $1 == restore ]]; then echo "Restored station data. Previous directory retained at $work/original"; fi
echo "Done. Keep backups private and outside the web root."
