#!/usr/bin/env bash
# Upgrade the standard existing deployment without regenerating node.env or secrets.
set -euo pipefail
cd -- "$(dirname -- "$0")"
root=/opt/voxtower
service=voxtower.service
show_status() {
    local enabled state
    enabled=$(systemctl is-enabled "$service" 2>/dev/null || true)
    state=$(systemctl is-active "$service" 2>/dev/null || true)
    printf 'VoxTower: boot=%s, current=%s\n' "${enabled:-unknown}" "${state:-unknown}"
    if [[ $enabled != enabled ]]; then
        echo "Automatic startup not confirmed. To enable it: sudo systemctl enable --now $service"
    fi
}
if [[ ${1:-} == --status ]]; then
    show_status
    exit
fi
assets=(voxtower-core web/voxtower.js web/index.html)
for file in "${assets[@]}"; do
    [[ -s $file && -f $file && ! -L $file ]] || { echo "Missing package file: $file" >&2; exit 2; }
done
if [[ ${1:-} == --check-package ]]; then
    grep -q 'Web V39' web/index.html
    grep -q 'voxtower.js?v=' web/index.html
    echo "Package layout OK"
    exit
fi
[[ $# == 0 && $EUID == 0 && $(uname -s) == Linux && $(uname -m) == x86_64 ]] || { echo "Usage: sudo bash update.sh (Linux x86_64)" >&2; exit 2; }
command -v curl >/dev/null
command -v flock >/dev/null
exec 8>/run/voxtower-update.lock
flock -n 8 || { echo 'Another update is running.' >&2; exit 1; }
[[ -s /etc/voxtower/node.env && -s /etc/voxtower/host.key && -d /var/lib/voxtower && ! -L $root && ! -L $root/web ]] || { echo 'Existing standard installation required.' >&2; exit 1; }
for file in "${assets[@]}"; do
    [[ -s $root/$file && -f $root/$file && ! -L $root/$file ]] || { echo "Not a standard installation: $root/$file" >&2; exit 1; }
done
healthy(){
    systemctl is-active --quiet "$service" && [[ $(curl -fsS --max-time 3 http://127.0.0.1:18987/healthz) == ok ]]
}
healthy || { echo 'Existing service is not healthy on port 18987. No changes made.' >&2; exit 1; }
pid=$(systemctl show -p MainPID --value "$service")
[[ $(readlink "/proc/$pid/exe") == "$root/voxtower-core" ]] || { echo 'Unexpected running executable. Update manually.' >&2; exit 1; }
changed=()
for file in "${assets[@]}"; do
    if [[ ! -e $root/$file ]] || ! cmp -s "$file" "$root/$file"; then changed+=("$file"); fi
done
if (( ${#changed[@]} == 0 )); then echo 'Already up to date.'; show_status; exit; fi
restart=0
if [[ ${changed[0]} == voxtower-core ]]; then restart=1; fi
umask 077
if grep -q -- '-station-dir /var/lib/voxtower' /etc/systemd/system/voxtower.service; then
    bash backup.sh preflight
fi
backup=$(mktemp -d /opt/voxtower-backup.XXXXXXXX)
mkdir -p "$backup/web"
for file in "${assets[@]}"; do
    if [[ -f $root/$file ]]; then cp -p "$root/$file" "$backup/$file"; fi
done
echo "Program backup: $backup"
publish(){
    local src=$1 file=$2 mode=0644 tmp
    if [[ $file == voxtower-core ]]; then mode=0755; fi
    tmp=$(mktemp "$root/$file.XXXXXXXX") || return 1
    install -m "$mode" "$src/$file" "$tmp" && mv -fT "$tmp" "$root/$file"
}
rollback(){
    trap - EXIT
    echo "Update failed. Restoring program files from $backup" >&2
    for file in "${changed[@]}"; do
        if [[ -f $backup/$file ]]; then publish "$backup" "$file" || echo "Restore failed: $file" >&2
        fi
    done
    if ((restart)); then systemctl restart "$service" || echo "Check journalctl -u $service" >&2; fi
    exit 1
}
trap rollback EXIT
for file in "${changed[@]}"; do publish . "$file"; done
if ((restart)); then systemctl restart "$service"; fi
for attempt in {1..12}; do
    sleep 1
    if healthy && curl -fsS --max-time 3 http://127.0.0.1:18987/ | grep -F 'Web V39' >/dev/null; then
        if [[ -f $root/backup.sh ]]; then install -m 0700 backup.sh "$root/backup.sh"; fi
        trap - EXIT
        echo "VoxTower V39 ready. Service restart: $restart"
        show_status
        exit 0
    fi
done
exit 1
