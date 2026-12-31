#!/usr/bin/env bash
# Standard Linux installation. This program must run from a root-owned folder.
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"
[[ $EUID == 0 && $(uname -s) == Linux ]] || exit 2
data=/var/lib/voxtower
vault=/var/backups/voxtower
etc=/etc/voxtower
pass=$etc/backup.pass
service=voxtower.service
core=./voxtower-core
[[ -f $core && ! -L $core && -d $data && ! -L $data && ! -L $vault && -s $etc/node.env && -s $etc/host.key ]] || { echo "Standard installation required"; exit 1; }
grep -q -- '-station-dir /var/lib/voxtower' /etc/systemd/system/voxtower.service || { echo 'Standard station unit required'; exit 1; }
chmod u+x "$core"
if [[ ${1:-} != preflight ]]; then
    exec 8>/run/voxtower-update.lock
    flock -n 8 || { echo "Another maintenance operation is running"; exit 1; }
fi
if grep -qx 'VOX_MASTER_FILE=/etc/voxtower/master.key' "$etc/node.env"; then
    export VOX_MASTER_FILE=$etc/master.key
    [[ -s $VOX_MASTER_FILE ]] || { echo "Missing station master key"; exit 1; }
fi
install -d -m 0700 "$vault"
case "${1:-}" in
  schedule)
    [[ ${2:-} =~ ^(daily|weekly)$ && ${3:-} =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || { echo "schedule daily|weekly HH:MM [keep-count days MiB]"; exit 2; }
    keep=${4:-7}; days=${5:-30}; mib=${6:-2048}
    for arg in "$keep" "$days" "$mib"; do [[ $arg =~ ^[1-9][0-9]{0,5}$ ]] || exit 2; done
    when="*-*-* $3:00"
    if [[ $2 == weekly ]]; then when="Sun $when"; fi
    if [[ ! $core -ef /opt/voxtower/voxtower-core ]]; then
      cmp -s "$core" /opt/voxtower/voxtower-core || { echo "Upgrade the running core before scheduling"; exit 1; }
    fi
    if [[ ! $0 -ef /opt/voxtower/backup.sh ]]; then install -m 0700 backup.sh /opt/voxtower/backup.sh; fi
    cat >/etc/systemd/system/voxtower-backup.service <<EOF
[Unit]
Description=VoxTower verified encrypted backup
[Service]
Type=oneshot
UMask=0077
Nice=15
IOSchedulingClass=idle
ExecStart=/bin/bash /opt/voxtower/backup.sh auto $keep $days $mib
EOF
    cat >/etc/systemd/system/voxtower-backup.timer <<EOF
[Unit]
Description=VoxTower backup schedule
[Timer]
OnCalendar=$when
Persistent=true
[Install]
WantedBy=timers.target
EOF
    systemctl daemon-reload
    systemctl enable voxtower-backup.timer
    systemctl restart voxtower-backup.timer
    echo "Scheduled: $when (server time). Save $pass separately after the first backup."
    exit ;;
  disable) systemctl disable --now voxtower-backup.timer; exit ;;
  backup|preflight) ;;
  auto) [[ $# == 4 ]] || exit 2; for arg in "$2" "$3" "$4"; do [[ $arg =~ ^[1-9][0-9]{0,5}$ ]] || exit 2; done ;;
  verify|restore)
    [[ ${2:-} =~ ^[a-zA-Z0-9._-]+$ && $2 != . && $2 != .. && ! -L $vault/$2 ]] || exit 2
    if [[ $1 == restore && ${3:-} != --confirm ]]; then echo 'Restore needs --confirm'; exit 2; fi ;;
  *) echo 'Usage: backup.sh backup | verify ID | restore ID --confirm | schedule daily|weekly HH:MM [count days MiB] | disable'; exit 2 ;;
esac
work=$(mktemp -d /var/lib/.voxtower-maint.XXXXXXXX)
rollback=0
running=0
partial=
cleanup(){
    local status=$?
    trap - EXIT
    if ((rollback)); then
        if [[ -d $work/original ]]; then
            systemctl stop "$service" || true
            if [[ -d $data ]]; then mv -T "$data" "$work/failed"; fi
            mv -T "$work/original" "$data"
        fi
        if ((running)); then systemctl start "$service" || echo "Check service state" >&2; fi
    fi
    if [[ -n $partial ]]; then rm -f -- "$partial/bundle.age"; rmdir "$partial" || true; fi
    rm -f -- "$work"/{station.zip,bundle.tar,source.tar,source.zip,host.key,node.env,voxtower.service}
    if ! rmdir "$work" 2>/dev/null; then echo "Private recovery directory retained: $work"; fi
    exit "$status"
}
trap cleanup EXIT
if [[ $1 == verify || $1 == restore ]]; then
    src=$vault/$2
    if [[ -f $src/bundle.age && ! -L $src/bundle.age ]]; then
        "$core" -decrypt-file "$src/bundle.age" -backup-pass-file "$pass" -out "$work/source.tar"
        tar -xOf "$work/source.tar" station.zip >"$work/source.zip"
        archive=$work/source.zip
    else
        archive=$src/station.zip
        [[ -f $archive && ! -L $archive ]] || { echo "Missing backup"; exit 1; }
    fi
    "$core" -verify-backup "$archive"
    if [[ $1 == verify ]]; then exit; fi
    "$core" -restore "$archive" -station-dir "$work/new"
    if [[ -n ${VOX_MASTER_FILE:-} ]]; then "$core" -protect-secrets -station-dir "$work/new"; fi
    chown -R voxtower:voxtower "$work/new"
    if systemctl is-active --quiet "$service"; then running=1; fi
    rollback=1
    systemctl stop "$service"
fi
if [[ ! -e $pass ]]; then
    if compgen -G "$vault/*/bundle.age" >/dev/null; then echo "Missing $pass. Recover it before continuing."; exit 1; fi
    "$core" -init-master "$pass"
    echo "New backup password file: $pass. Store a private copy off this host."
fi
[[ -f $pass && ! -L $pass ]] || exit 1
chmod 0600 "$pass"
# An unrelated write can race the snapshot. Retry without stopping the live server.
snapshot(){
    for attempt in 1 2 3; do
        if "$core" -backup "$work/station.zip" -station-dir "$data"; then return 0; fi
        sleep 1
    done
    return 1
}
if snapshot; then
    install -m 0600 "$etc/node.env" "$etc/host.key" /etc/systemd/system/voxtower.service "$work/"
    tar -C "$work" -cf "$work/bundle.tar" station.zip node.env host.key voxtower.service
    partial=$(mktemp -d "$vault/.new-XXXXXXXX")
    "$core" -encrypt-file "$work/bundle.tar" -backup-pass-file "$pass" -out "$partial/bundle.age"
    "$core" -decrypt-file "$partial/bundle.age" -backup-pass-file "$pass"
    id="$1-$(date -u +%Y%m%d-%H%M%S)-${partial##*-}"
    [[ ! -e $vault/$id ]] || exit 1
    mv -T "$partial" "$vault/$id"
    partial=
    echo "Verified encrypted backup: $id"
elif [[ $1 != restore ]]; then
    echo "Unable to create a verified backup" >&2
    exit 1
else
    echo "Live snapshot unavailable. Keeping the original directory." >&2
fi
if [[ $1 == auto ]]; then
    count=0; bytes=0; cutoff=$(( $(date +%s)-$3*86400 ))
    while read -r mtime item; do
        [[ $item =~ ^auto-[0-9]{8}-[0-9]{6}-[a-zA-Z0-9]{8}$ && -f $vault/$item/bundle.age && ! -L $vault/$item/bundle.age ]] || continue
        size=$(stat -c %s "$vault/$item/bundle.age")
        if [[ $item != "$id" ]] && ((count>=$2 || ${mtime%.*}<cutoff || bytes+size>$4*1048576)); then
            rm -- "$vault/$item/bundle.age"; rmdir "$vault/$item" || true
        else
            count=$((count+1)); bytes=$((bytes+size))
        fi
    done < <(find "$vault" -mindepth 1 -maxdepth 1 -type d -name 'auto-*' -printf '%T@ %f\n' | sort -rn)
fi
if [[ $1 == restore ]]; then
    mv -T "$data" "$work/original"
    mv -T "$work/new" "$data"
    if ((running)); then
        systemctl start "$service"
        for i in {1..12}; do
            if systemctl is-active --quiet "$service" && [[ $(curl -fsS --max-time 2 http://127.0.0.1:18987/healthz 2>/dev/null) == ok ]]; then rollback=0; break; fi
            sleep 1
        done
        ((rollback==0)) || { echo "Health check failed"; exit 1; }
    else
        rollback=0
    fi
    echo "Restored station data. Original retained at $work/original"
fi
