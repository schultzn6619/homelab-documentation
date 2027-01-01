#!/usr/bin/env bash
# /usr/local/bin/homelab-backup.sh
set -uo pipefail
umask 077   # dumps and copies in staging are root-only

export RESTIC_REPOSITORY="/var/backups/restic-repo"
export RESTIC_PASSWORD_FILE="/root/.restic-password"

STAGING="/var/backups/staging"   # staging also on the SSD now
UNIFI_BACKUPS="/home/uosserver/.local/share/containers/storage/volumes/uosserver_data/_data/unifi/data/backup/autobackup"
FAILED=()

# Run one step; on failure record it and carry on, so one broken source
# cannot cancel the backup of everything else.
step() {
  local name="$1"; shift
  if "$@"; then
    echo "ok: $name"
  else
    echo "FAILED: $name" >&2
    FAILED+=("$name")
  fi
}

# Consistent copy of a SQLite database that is in use
sqlite_copy() {
  python3 -I -c 'import sqlite3,sys; s=sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True); d=sqlite3.connect(sys.argv[2]); s.backup(d); d.close()' "$1" "$2"
}

# pg_dump inside a container to a file in staging; drop the file if the dump fails
pg_dump_to() {
  local container="$1" user="$2" db="$3" out="$4"
  docker exec "$container" pg_dump -U "$user" -d "$db" > "$out" || { rm -f "$out"; return 1; }
}

# Start from an empty staging dir; a failed run may have left files behind
mkdir -p "$STAGING"
chmod 700 "$STAGING"
rm -rf "${STAGING:?}"/*

# --- Postgres-backed services: dump, don't raw-copy ---
step "immich database"    pg_dump_to immich_postgres immich immich "$STAGING/immich-postgres.sql"
step "nextcloud database" pg_dump_to nextcloud-aio-database nextcloud nextcloud_database "$STAGING/nextcloud-postgres.sql"

# --- UniFi OS Server: copy the controller's own scheduled backup files ---
step "unifi autobackups" cp -a "$UNIFI_BACKUPS" "$STAGING/unifi-autobackup"

# --- Flat-file services (read from HDD, written to SSD staging) ---
vaultwarden_state() {
  local src=/mnt/storage/vaultwarden dst="$STAGING/vaultwarden"
  rsync -a --exclude '/data/db.sqlite3*' "$src/" "$dst/" &&
  sqlite_copy "$src/data/db.sqlite3" "$dst/data/db.sqlite3"
}
step "vaultwarden" vaultwarden_state
step "obsidian livesync" cp -a /mnt/storage/obsidian-livesync "$STAGING/obsidian-livesync"
step "nextcloud files"   cp -a /mnt/storage/nextcloud "$STAGING/nextcloud-data"

# --- Music: Navidrome database (consistent SQLite snapshot), job state, slskd config ---
music_meta() {
  mkdir -p "$STAGING/music" &&
  python3 -I -c 'import sqlite3,sys; s=sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True); d=sqlite3.connect(sys.argv[2]); s.backup(d); d.close()' \
    /mnt/storage/music/navidrome/navidrome.db "$STAGING/music/navidrome.db" &&
  cp -a /mnt/storage/music/discover-state "$STAGING/music/discover-state" &&
  cp -a /mnt/storage/music/slskd/slskd.yml "$STAGING/music/slskd.yml"
}
step "music database" music_meta

# --- Home Assistant: config and .storage, plus a consistent snapshot of the recorder database ---
homeassistant_config() {
  local src=/mnt/storage/homeassistant/config dst="$STAGING/homeassistant"
  rsync -a --exclude 'home-assistant_v2.db*' --exclude '*.log*' "$src/" "$dst/" &&
  python3 -I -c 'import sqlite3,sys; s=sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True); d=sqlite3.connect(sys.argv[2]); s.backup(d); d.close()' \
    "$src/home-assistant_v2.db" "$dst/home-assistant_v2.db"
}
step "home assistant" homeassistant_config

# --- Nginx Proxy Manager and Arcane (homelab-core volumes) ---
# Files are copied as they are; each SQLite database gets a consistent snapshot instead.
VOLUMES=/var/lib/docker/volumes
npm_state() {
  local dst="$STAGING/npm"
  mkdir -p "$dst" &&
  rsync -a --exclude 'database.sqlite*' --exclude 'logs/' "$VOLUMES/homelab-core_npm_data/_data/" "$dst/data/" &&
  sqlite_copy "$VOLUMES/homelab-core_npm_data/_data/database.sqlite" "$dst/data/database.sqlite" &&
  rsync -a "$VOLUMES/homelab-core_npm_letsencrypt/_data/" "$dst/letsencrypt/"
}
step "nginx proxy manager" npm_state
arcane_state() {
  local src="$VOLUMES/homelab-core_arcane_data/_data" dst="$STAGING/arcane" db
  mkdir -p "$dst" &&
  rsync -a --exclude '*.db' --exclude '*.db-*' --exclude 'initial-admin-password' "$src/" "$dst/" &&
  for db in "$src"/*.db; do sqlite_copy "$db" "$dst/$(basename "$db")" || return 1; done &&
  cp -a /home/admin/homelab/homelab-core/arcane.env "$dst/arcane.env"   # encryption key for the stored settings
}
step "arcane" arcane_state

# --- n8n: config (holds the credentials encryption key), workflows, consistent database copy ---
n8n_state() {
  local src=/mnt/storage/n8n dst="$STAGING/n8n"
  rsync -a --exclude 'database.sqlite*' --exclude '*.log' --exclude 'crash.journal' "$src/" "$dst/" &&
  sqlite_copy "$src/database.sqlite" "$dst/database.sqlite"
}
step "n8n" n8n_state

# --- Ours: consistent database copy, plus the app with its Compose file and .env ---
# The database goes first and the photos later, so every photo the copy mentions is already on disk.
ours_state() {
  local dst="$STAGING/ours"
  mkdir -p "$dst/app" &&
  sqlite_copy /mnt/storage/ours/ours.db "$dst/ours.db" &&
  rsync -a --exclude '/node_modules/' --exclude '/data/' /home/admin/projects/ours/ "$dst/app/"
}
step "ours" ours_state

# --- Host configuration: Compose files with their .env files, scripts, units, settings ---
# The restic password is left out: it is needed before any of this can be read.
host_config() {
  local dst="$STAGING/host-config"
  mkdir -p "$dst" &&
  rsync -aR --exclude '/home/admin/homelab/immich/cache/' \
    /home/admin/homelab /usr/local/bin /etc/systemd/system /etc/apcupsd /etc/netplan /etc/ufw \
    /etc/docker/daemon.json /etc/smartd.conf /etc/ssh/sshd_config.d /etc/sysctl.d /etc/fail2ban/jail.local \
    /etc/discord-notify.env /etc/heartbeat.env /etc/image-update-check.env "$dst/" &&
  dpkg --get-selections > "$dst/packages.txt" && apt-mark showmanual > "$dst/packages-manual.txt"
}
step "host config" host_config

# --- Back up staging with restic (writes land on the SSD) ---
step "restic backup" restic backup "$STAGING" --tag homelab-daily

# --- Media libraries: backed up in place (no staging copy); restic only adds new files ---
# The repo is on the system SSD, so refuse if a library wouldn't leave 20 GB free.
# Usage: library_backup <name> <tag> <path>...
library_backup() {
  local name=$1 tag=$2 need free; shift 2
  need=$(( $(du -sck "$@" | tail -1 | cut -f1) + 20*1024*1024 ))
  free=$(df -k --output=avail "$RESTIC_REPOSITORY" | tail -1)
  if [ "$free" -lt "$need" ]; then
    echo "$name: not enough space on the backup disk (free ${free}K, need ${need}K)" >&2
    return 1
  fi
  restic backup "$@" --tag "$tag"
}
step "music library" library_backup "music library" homelab-music /mnt/storage/music/library

# Immich: originals, uploads in progress, profile pictures and Immich's own DB dumps.
# thumbs/ and encoded-video/ are left out: Immich regenerates them from the originals.
IMMICH_LIB=/mnt/storage/immich/library
step "immich library" library_backup "immich library" homelab-immich \
  "$IMMICH_LIB/library" "$IMMICH_LIB/upload" "$IMMICH_LIB/profile" "$IMMICH_LIB/backups"

# Ours: outfit and memory photos (the database is in the daily backup above)
step "ours photos" library_backup "ours photos" homelab-ours /mnt/storage/ours/photos

# --- Prune: keep 7 daily, 4 weekly and 6 monthly snapshots per group ---
# Snapshots tagged "keep" (restic tag --add keep <id>) are never pruned; remove the tag to release one.
# Skipped after any failure, so an incomplete run never pushes out a good snapshot.
if [ "${#FAILED[@]}" -eq 0 ]; then
  step "restic forget" restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --keep-tag keep --prune
fi

# --- Clean staging so next run starts fresh ---
rm -rf "${STAGING:?}"/*

if [ "${#FAILED[@]}" -gt 0 ]; then
  echo "Backup finished with ${#FAILED[@]} failed step(s): ${FAILED[*]}" >&2
  exit 1
fi
echo "Backup finished: all steps ok"
