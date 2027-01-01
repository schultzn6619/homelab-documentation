# Services

Per-service reference. Versions are what was running on 2026-10-13. Hostnames are prefixes of `example.duckdns.org`.

## Summary

| Service | Version | Managed by | Compose project (real path) | Data | Restart |
|---|---|---|---|---|---|
| Nginx Proxy Manager | 2.17.1 (pinned) | Compose | `homelab-core` (`~/homelab/homelab-core`) | volumes `npm_data`, `npm_letsencrypt` | unless-stopped |
| Arcane | 3.5.0 (pinned) | Compose | `homelab-core` | volume `arcane_data` | unless-stopped |
| Immich | 4.0.1 (pinned) | Compose | `immich` (`~/homelab/immich`) | `/mnt/storage/immich` | always |
| Nextcloud AIO | Nextcloud 35.0.4 | Compose + AIO | `nextcloud` (`~/homelab/nextcloud`) | `/mnt/storage/nextcloud`, AIO volumes | always |
| Vaultwarden | 1.38.0 (pinned) | Compose | `vaultwarden` (`/mnt/storage/vaultwarden`) | `/mnt/storage/vaultwarden/data` | unless-stopped |
| Obsidian LiveSync (CouchDB + CLI) | CouchDB 3.5.4, LiveSync CLI 1.0.58 (both pinned) | Compose | `obsidian-livesync` (`/mnt/storage/obsidian-livesync`) | `/mnt/storage/obsidian-livesync` | unless-stopped |
| n8n | 3.7.6 (pinned) | Compose | `n8n` (`~/homelab/n8n`) | `/mnt/storage/n8n` | unless-stopped |
| Navidrome | 0.66.0 (pinned) | Compose | `music` (`~/homelab/music`) | `/mnt/storage/music/navidrome`, library `/mnt/storage/music/library` | unless-stopped |
| slskd (Soulseek client) | 0.26.2 (pinned) | Compose | `music` | `/mnt/storage/music/slskd` | unless-stopped |
| IT-Tools | `2024.10.22-7ca5933` (pinned; upstream unchanged since 2024) | Compose | `utilities` (`~/homelab/utilities`) | none | unless-stopped |
| SnapOtter | 2.4.0 (pinned) | Compose | `utilities` | volume `SnapOtter-data` | unless-stopped |
| Home Assistant | 2026.12.3 (pinned) | Compose | `homeassistant` (`~/homelab/homeassistant`) | `/mnt/storage/homeassistant/config` | unless-stopped |
| Ours | 0.1.0 (built locally) | Compose | `ours` (`~/projects/ours`) | `/mnt/storage/ours` | unless-stopped |
| UniFi OS Server | 5.1.42 | systemd + rootless Podman | – | `uosserver` user's Podman storage | on-failure |

Sanitised copies of every Compose file are in [`compose/`](../compose).

## Core stack (`homelab-core`)

Defines the shared `proxy` network and the three infrastructure containers.

### Nginx Proxy Manager

- Image `jc21/nginx-proxy-manager:2.17.1`, static address `172.18.255.10` on `proxy`, at the top of the subnet because Docker hands out free addresses from the bottom.
- Publishes 80, 443, and the admin UI on 81, all bound to the LAN address only.
- Holds one wildcard certificate obtained with the DuckDNS DNS-01 plugin. The DuckDNS token lives inside the `npm_letsencrypt` volume.
- Proxy host definitions live in the `npm_data` volume (SQLite database plus generated nginx config). They are listed in [networking](networking.md#reverse-proxy-hosts) and are in the nightly backup, but not version-controlled.

### Arcane

Container and Compose management UI. It replaced Portainer on 2026-11-25.

- Image `getarcaneapp/manager:v3.5.0`, UI on 3552. No published port: it is reached only through NPM as `arcane.`. Portainer also published 9000 on the LAN address.
- Mounts the Docker socket read-write, which is equivalent to root on the host.
- Works directly on Compose folders on disk. `~/homelab` is the projects directory, and `/mnt/storage/vaultwarden` and `/mnt/storage/obsidian-livesync` are mounted at their real paths and scanned through `/mnt/storage`. Inside the container, `/mnt/storage` contains only those two folders. All nine projects show up, and edits in Arcane change the same files as editing by hand. It runs as UID 1000, so it cannot edit the root-owned `~/homelab/nextcloud/docker-compose.yml` or read `vaultwarden/data`.
- `ARCANE_ENCRYPTION_KEY` is in `~/homelab/homelab-core/arcane.env` (mode 600, see [`arcane.env.example`](../compose/homelab-core/arcane.env.example)). Users, settings and sessions are in the `arcane_data` volume. Both are in the nightly backup.
- Arcane sends an anonymous usage heartbeat by default. `ANALYTICS_ENABLED=false` is set, and `checkin.getarcane.app` resolves to `0.0.0.0` inside the container in case the variable is not honoured.
- Trusts `X-Forwarded-For` only from NPM's address (`ARCANE_TRUSTED_PROXIES`). Without that setting, login rate limits would apply to every user together.
- Redeploying `homelab-core` from Arcane restarts Arcane itself, and NPM too. Use the shell for that project.

## Immich

Photo and video library with face and object search.

| Container | Image | Role |
|---|---|---|
| `immich_server` | `ghcr.io/immich-app/immich-server:v4.0.1` | API, web UI, background jobs (port 2283). `./cache` is mounted at `/cache` for data Immich can download again |
| `immich_machine_learning` | `ghcr.io/immich-app/immich-machine-learning:v4.0.1` | CPU inference with the `v2` model exports (`MACHINE_LEARNING_MODEL_REVISION`); model cache in volume `immich_model-cache` |
| `immich_postgres` | `ghcr.io/immich-app/postgres:19-vectorchord1.5.0` (digest-pinned) | PostgreSQL 19 with VectorChord 1.5.0 and pgvector |
| `immich_redis` | `valkey/valkey:9` (digest-pinned) | Job queue |

- Library at `/mnt/storage/immich/library` (17 GB), database at `/mnt/storage/immich/postgres`. The database is tuned for spinning disk (`DB_STORAGE_TYPE: HDD`).
- Inference runs on the CPU; the installed GPU is not usable for it. This workload is what the thermal watchdog guards.
- All four containers are on the `proxy` network.
- Pinned with `IMMICH_VERSION=v4.0.1` in `.env`. The server, ML, Valkey and Postgres images are Arcane-patched local tags (`-patched`, `pull_policy: never`), so upgrades are manual: read the release notes, pull the new images (Valkey and Postgres by upstream's digest), patch each in Arcane, change `IMMICH_VERSION`, then `docker compose up -d`. Back up the database first, because migrations are one-way.
- The cluster lives in `/mnt/storage/immich/postgres/19`, because the volume is still mounted at the pre-18 path `/var/lib/postgresql/data` and the image keeps a newer cluster in a `<major>` subfolder there. It was upgraded from PostgreSQL 14 on 2026-12-21 with upstream's one-off `19-vectorchord1.5.0-upgrade` image (`pg_upgrade` in copy mode). The old cluster is in `14.bak` beside it. The weekly update check reports new releases.

## Nextcloud AIO

The Compose file only starts the AIO master container. The master then creates and manages the rest through the Docker socket.

| Container | Role |
|---|---|
| `nextcloud-aio-mastercontainer` | AIO admin interface, `https://192.168.1.10:8091` (container port 8080, self-signed certificate) |
| `nextcloud-aio-apache` | Web front end on port 11000, joined to `proxy`, no host port |
| `nextcloud-aio-nextcloud` | PHP application |
| `nextcloud-aio-database` | PostgreSQL |
| `nextcloud-aio-redis` | Cache and locking |
| `nextcloud-aio-notify-push` | Client push |
| `nextcloud-aio-imaginary` | Image previews |
| `nextcloud-aio-watchtower` | Runs on demand to update the master container |

- Runs in reverse-proxy mode: `APACHE_PORT=11000`, `APACHE_ADDITIONAL_NETWORK=proxy`, `APACHE_IP_BINDING=@INTERNAL` (AIO publishes no host port for Apache), and `SKIP_DOMAIN_VALIDATION=true` because the domain is not publicly reachable.
- User files are on the data disk (`NEXTCLOUD_DATADIR=/mnt/storage/nextcloud`); application code and the database are in named volumes on the NVMe.
- Optional AIO containers (Collabora, Talk, ClamAV, Fulltextsearch, Whiteboard) are not enabled.
- Updates are done from the AIO interface. AIO's built-in Borg backup is not configured; the host backup script dumps the database instead.

## Vaultwarden

- Image `vaultwarden/server:1.38.0`, SQLite database and attachments in `/mnt/storage/vaultwarden/data` (root-only, mode 700; the container runs as root).
- `SIGNUPS_ALLOWED=false`: there is one account, and new users join by invitation. Invitations stay enabled, so the web vault still shows its sign-up page, but registration without an invitation is refused.
- The admin page is enabled, with `ADMIN_TOKEN` stored as an Argon2 hash in the root-only `.env`.
- Sends invitations and other mail through Gmail SMTP. To change the account or app password, run `sudo bash /mnt/storage/vaultwarden/set-smtp.sh` ([copy](../scripts/vaultwarden-set-smtp.sh)).
- Pinned to a version tag and updated by hand (see [update policy](#update-policy)).

## Trilium (removed)

- Removed on 2026-10-25 after the migration to Obsidian LiveSync: container and image deleted with `docker compose down` in `/mnt/storage/trilium`.
- The archived data in `/mnt/storage/trilium` was deleted later the same day and removed from the nightly backup. The notes themselves live on in the Obsidian vault.

## Obsidian LiveSync

Replaces Trilium as the notes system (migrated 2026-10-25). Notes are an Obsidian vault synced between devices by the [Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync) plugin, with CouchDB on this host as the sync server.

- `couchdb` (`couchdb:3`): the sync database `obsidiannotes`. Provisioned with LiveSync's `couchdb-init.sh` (single node, `require_valid_user`, CORS for `app://obsidian.md`, `capacitor://localhost`, `http://localhost`, raised request and document size limits). The provisioned settings persist in `couchdb-etc/docker.ini`. Admin credentials are in `.env`. No host port is published; it is reached on `proxy` as `couchdb:5984`.
- `livesync-cli` (`ghcr.io/vrtmrz/livesync-cli:1.0.58-cli`, pinned): a headless LiveSync client running `daemon`. It mirrors the vault as plain Markdown into `/mnt/storage/obsidian-livesync/vault`, so the server always holds a readable copy that the nightly backup picks up. Its local PouchDB and settings are in `cli-db/`.
- Vault contents are end-to-end encrypted, including file paths: CouchDB only holds ciphertext. The E2EE passphrase, Setup URI passphrase, and ID recovery code are in `secrets/livesync.env` (mode 600), and the generated Setup URIs in `secrets/gen-*.txt`. Losing the E2EE passphrase makes the CouchDB data unreadable, though the plain copy in `vault/` survives.
- Clients join with the Setup URI for `https://obsidian.example.duckdns.org`; the CLI uses one generated with the same ID recovery code that points at `http://couchdb:5984`.
- Both images are pinned to version tags and updated by hand. `livesync-cli` was pinned first, because 1.0.44 broke the daemon (see the [changelog](../CHANGELOG.md#pinned-livesync-cli-after-a-broken-update)). Update it by hand: read the release notes, back up `cli-db/` and `vault/`, change the tag, `docker compose up -d livesync-cli`, then check the log reaches "LiveSync active".

## n8n

- Image `n8nio/n8n:3.7.6` (pinned), state (SQLite database, credentials encryption key, workflows) in `/mnt/storage/n8n`.
- Configured for `https://n8n.example.duckdns.org`.
- Updated by hand; the weekly update check reports new releases. Not included in the backup script.
- Bind-mounts the vault folder `/mnt/storage/obsidian-livesync/vault/Rocketbook Inbox` at `/home/node/.n8n-files/rocketbook`. n8n 2.x and later only let file nodes use `~/.n8n-files`, and mounting just this folder keeps n8n out of the rest of the vault.

### Workflow "Rocketbook → Obsidian"

Source: [`compose/n8n/workflows/rocketbook-obsidian.json`](../compose/n8n/workflows/rocketbook-obsidian.json), generated by `build_rocketbook_workflow.py`. Active.

1. IMAP trigger on the `Rocketbook` mailbox (credential "IMAP account"); unread messages are processed and marked as read.
2. Each attachment is saved to `Rocketbook Inbox/scans/` as `YYYY-MM-DD HHmmss <title>.pdf` (or `.jpg`). Rocketbook's default subject, `RB <scan time>.pdf-<send time>`, becomes the scan time plus the title "Rocketbook scan"; any other subject (for example a Smart Title) is used as the title with the email's arrival time.
3. Text is extracted from each PDF (failures are tolerated, e.g. for images).
4. One note per email, `Rocketbook Inbox/YYYY-MM-DD HHmmss <title>.md`, with front matter (`created` = scan time, `received`, `source: rocketbook`, `email_subject`, tag `rocketbook`), an embed of each scan, and collapsed callouts holding the email text and the PDF text.
5. If the subject (a Rocketbook Smart Title such as `##DE L3a##`) or a `##...##` code in the scanned text names a class and lecture, the note also gets `class` and `lecture` properties. Codes: `DE` Digital Electronics, `LF` Linux Fundamentals, `NA` Network Admin 1, `STS` Science, Tech, and Society; the lecture is `L<n>` with an optional `a`/`b` (`L3a`, `Lec 3`, `lecture 3b`). The table is `CLASSES` in the "Build note" node.
6. `rocketbook-filer.path` notices the change in the inbox and runs [`rocketbook-filer.py`](../scripts/rocketbook-filer.py), which moves every inbox note with both properties, and its embedded scans, into `<class>/Lecture <n>/`, creating the lecture folder if needed. It only files into class folders that already exist; anything else stays in the inbox. Adding the two properties by hand on any device files a note the same way.
7. `livesync-cli` syncs the resulting files to every device.

n8n can still only write to `Rocketbook Inbox`; the moving happens in the filer because n8n's file node cannot create folders. The filer runs as the admin user (`rocketbook-filer.service`, [unit files](../system/)).

A copy with a manual trigger and three fake emails (a Smart Title code, a default subject, a code only in the text), "Rocketbook → Obsidian (test)", exercises steps 2 to 6 without mail: `docker exec -e N8N_RUNNERS_BROKER_PORT=5699 n8n n8n execute --id=rbTestPipeline01` (the alternate broker port avoids a clash with the running instance). It writes into `Lecture 9` of two classes and into the inbox; delete those test files and the two `Lecture 9` folders afterwards.

## Music (Navidrome + slskd)

Self-hosted replacement for Spotify. Navidrome is the player (Subsonic API; iPhone client Amperfy), slskd downloads from the Soulseek network. [Compose file](../compose/music/docker-compose.yml).

- Library: `/mnt/storage/music/library`, mounted read-only into Navidrome, rescanned every 15 minutes. slskd writes finished downloads to `library/soulseek/`; partial files go to `/mnt/storage/music/incomplete` so Navidrome never sees them.
- slskd shares nothing (no shared directories configured). Some Soulseek users refuse uploads to peers that share nothing.
- The Soulseek peer port 50300/tcp is published on the host but not forwarded on the router, so peers can't connect in directly; searches and downloads still work.
- ListenBrainz scrobbling is enabled server-wide; each user links a token in Navidrome's personal settings.
- slskd's API is also published on `127.0.0.1:5030` for the Discover Weekly job.

### Discover Weekly job

[`discover-weekly.py`](../scripts/discover-weekly.py), installed as `/usr/local/bin/discover-weekly.py`, run by `discover-weekly.timer` every Monday at 08:00 ([unit files](../system/)) as the admin user, with the slskd login from the music `.env`.

1. **Cleanup.** Songs it fetched more than 28 days ago are deleted unless the Navidrome user starred them, rated them 4+, or played them at least twice (read from Navidrome's database, read-only). Kept songs stay where they are.
2. **Pick.** The newest ListenBrainz "Weekly Exploration" playlist if it hasn't expired, then ListenBrainz collaborative-filtering recommendations the user has never listened to. Skips songs already in the library or tried before, and takes at most 2 per artist.
3. **Download.** Searches slskd for each song and ranks results: the title and artist must appear in the path, the length must be within 10 s, remixes/instrumentals/sped-up versions are rejected, FLAC beats MP3 (MP3 must be ≥256 kbps), and free upload slots and short queues are preferred. A source that hasn't started after 10 minutes, or stalls for 5, is cancelled and the next one is tried. 2-hour limit.
4. **Playlist.** Finished files are moved to `library/discover/<Monday's date>/<Artist> - <Title>.<ext>` and listed in `library/discover/Discover Weekly.m3u`, which Navidrome imports as a synced "Discover Weekly" playlist owned by the first admin.

The week is named by its Monday, so a rerun in the same week only tops up to 25 songs. State (what was fetched, kept, removed, not found) is in `/mnt/storage/music/discover-state/state.json`. Logs: `journalctl -u discover-weekly`. Options: `--dry-run`, `--count N`, `--no-cleanup`.

GET requests to ListenBrainz and slskd are retried up to 3 times (after 30, 60 and 120 s) on dropped connections, timeouts, 5xx or 429 responses and unreadable JSON. Other HTTP errors are raised at once, and POSTs are never retried, so a search or download is never queued twice.

- Pinned to a version tag and updated by hand (see [update policy](#update-policy)).

### Leaks organiser

[`leaks-organize.py`](../scripts/leaks-organize.py), installed as `/usr/local/bin/leaks-organize.py`, run every 15 minutes by `leaks-organize.timer` as the admin user ([unit files](../system/)). Needs `python3-mutagen` (apt).

1. **Sort.** A folder in `library/soulseek/` is moved to `library/leaks/<Artist>/` if its name or tags contain *unreleased*, *leak(s)*, *leaked*, *snippet(s)*, *OG file(s)* or *CDQ* (whole words, so "Luh Leakyz" doesn't count) and match exactly one of: Juice WRLD, Playboi Carti, Travis Scott, Yeat, Lil Uzi Vert. Folders touched in the last 5 minutes are skipped, and later files are merged into the same folder.
2. **Tag.** Every audio file under `library/leaks/<Artist>/` gets album artist = the artist, genre = Unreleased, and an album name built from its sub-folder names with quality labels like `[FLAC 16bit]` stripped and `(Unreleased)` appended. The artist is set unless the existing tag already names them. The title is rebuilt from the file name if it is empty or a placeholder like "Track 07". MusicBrainz album IDs are removed so leaks never merge with official albums. Files are only rewritten when something changes.

Options: `--dry-run`. Logs: `journalctl -u leaks-organize`. The Discover Weekly cleanup never touches `library/leaks/`.

## IT-Tools and SnapOtter

Two utility containers in the Compose project `utilities` ([Compose file](../compose/utilities/docker-compose.yml)), moved there from `docker run` on 2026-11-03. Neither publishes a port; NPM reaches them on `proxy`.

| | IT-Tools | SnapOtter |
|---|---|---|
| Image | `corentinth/it-tools:2024.10.22-7ca5933` | `snapotter/snapotter:2.4.0` (12.5 GB) |
| What it is | Collection of developer utilities | File conversion, compression, OCR, transcription, and local AI tools |
| Network | `proxy`, as `it-tools` | `proxy`, as `SnapOtter` with the alias `snapotter` |
| State | none | external volume `SnapOtter-data` (the data from the earlier container) |
| Restart policy | unless-stopped | unless-stopped |
| Health check | none | built into the image, `/api/v1/health` |

## Home Assistant

Home automation, Container install (no Supervisor, so no add-on store), added on 2026-11-25 ([Compose file](../compose/homeassistant/docker-compose.yml)).

- Image `homeassistant/home-assistant:2026.12.3` (Arcane-patched as `2026.12.3-patched`) from Docker Hub, so the weekly update check does not depend on GHCR.
- `network_mode: host`, so mDNS and SSDP discovery of LAN devices works. It listens on port 8123 on every interface. UFW only admits 8123 from `172.16.0.0/12`, so the LAN and the internet cannot reach it directly; it is reached through NPM as `ha.` (and directly over Tailscale, like every host port).
- NPM reaches it at the host address, like UniFi, because a host-network container is not on `proxy`. Home Assistant trusts `X-Forwarded-For` only from NPM's static address `172.18.255.10`.
- Since 2026.x the HTTP settings (reverse proxy, trusted proxies, port) live in `.storage/http`, edited in the UI under the network settings. `configuration.yaml` is read for them only once, on first start, and a changed setting is a trial that reverts after five minutes unless an admin confirms it. Keep `trusted_proxies` in step with NPM's address.
- No Zigbee, Z-Wave, Thread or Bluetooth hardware. The log shows a Bluetooth permission error at every start; it is harmless because the host has no adapter.
- Config, `.storage` and the SQLite recorder database are in `/mnt/storage/homeassistant/config` and are in the nightly backup.

## Ours

A self-built private web app with two accounts, and the only service reachable from the internet (through Tailscale Funnel). Node and SQLite in one container; the source is in a private repository.

- Deploy: `docker compose up -d --build` in `~/projects/ours`. The image is built locally, so the update check does not cover it; a Discord [reminder](#alerts) every two weeks does. Rebuild with `--pull` for base image fixes.
- Data: `/mnt/storage/ours` (mode 700) holds `ours.db` and `photos/`.
- Forgotten password: `docker compose exec ours node scripts/reset-password.js <username>`.
- `PUBLIC_URL` in `.env` must be the public address, or invite links point to the wrong place.
- It expects exactly one proxy in front of it. Another hop would make it record the wrong visitor address.

## UniFi OS Server

Ubiquiti's self-hosted controller package, version 5.1.42, running the UniFi Network application.

- Installed under `/var/lib/uosserver`, CLI at `/usr/local/bin/uosserver`.
- `uosserver.service` runs as the `uosserver` user and launches one rootless Podman container that carries its own systemd, nginx, MongoDB, and the UniFi applications.
- Ports are forwarded to the host by `pasta`; the full list is in [networking](networking.md#unifi-os-server-rootless-podman-forwarded-by-pasta).
- `uosserver-updater.service` (root) keeps it up to date.
- Data lives in Podman volumes mapped to `/var/lib/unifi` and `/var/lib/mongodb` inside the container.
- Because it listens on the host's own ports, UniFi devices can discover and adopt against the host address directly.

## Update policy

| Mechanism | Covers |
|---|---|
| Manual, pinned version tags, weekly update check | `npm`, `arcane`, `vaultwarden`, `couchdb`, `livesync-cli`, `navidrome`, `slskd`, `SnapOtter`, `homeassistant`, `n8n`, `immich_server`, `immich_machine_learning`, `it-tools` (its date-style tag is not checked) |
| Nextcloud AIO interface | All `nextcloud-aio-*` containers |
| UniFi OS Server updater | UniFi OS Server |
| `unattended-upgrades` | Ubuntu packages from the release and security pockets, plus Docker Engine, containerd and Tailscale from their own repositories |
| Tailscale auto-update | Tailscale |
| Manual | Other third-party APT packages |

There is no unattended image updater; Watchtower was removed on 2026-11-03. The services it used to update are pinned to the version tag they were running that day. n8n and Immich were pinned the same way on 2026-11-03. The Immich database and cache images are pinned by digest. The Nextcloud AIO master tracks `latest` and is updated through its own interface.

### Image update check

[`image-update-check.py`](../scripts/image-update-check.py), installed as `/usr/local/bin/image-update-check.py`, is run by `image-update-check.timer` every Monday at 09:00 ([unit files](../system/)) as the admin user. It pulls nothing and changes nothing.

- It finds every running container whose image tag is a version number, so a newly pinned service is covered automatically. It then lists that repository's tags on Docker Hub or GHCR and keeps newer tags of the same form. `2.45.3` is compared only with plain `x.y.z` tags, and `1.0.43-cli` only with `x.y.z-cli`, so variants such as `-alpine`, per-architecture and `pr-123` tags are ignored. On GHCR it lists only the tags pushed after the running one (GHCR lists tags oldest first), because Immich has about 245,000 tags; if GHCR doesn't know the running tag, it lists them all.
- When something is newer, it posts a list to a Discord channel through a webhook. Each entry gives the current tag, the newest tag, a note when the major version changes, and a release-notes link. If nothing is newer it stays quiet. If a lookup fails, it posts the error.
- The webhook comes from `/etc/discord-notify.env` (see [alerts](#alerts)). `/etc/image-update-check.env` (root, mode 600; [example](../system/image-update-check.env.example)) holds `IGNORE_TAGS`, which lists releases known to be bad as `container:tag` and currently holds `livesync-cli:1.0.44-cli`.
- Run by hand: `sudo systemctl start image-update-check`, or `python3 -I /usr/local/bin/image-update-check.py --dry-run` to print the report instead of posting it. `--test` posts a test message. Logs: `journalctl -u image-update-check`.

## Alerts

Problems are posted to a Discord channel through a webhook, with a mention of the admin's Discord account. The same webhook carries the weekly [image update check](#image-update-check), without a mention. Settings are in `/etc/discord-notify.env` (root, mode 600; [example](../system/discord-notify.env.example)): `DISCORD_WEBHOOK_URL`, `DISCORD_PING_USER_ID`, `NOTIFY_IGNORE_UNITS` (units that should never alert; empty), and the certificate check address and hostname. [`discord-notify.py`](../scripts/discord-notify.py) sends the messages and can be used by hand: `discord-notify.py [--ping] "title" "body"`.

| Source | What triggers it | How |
|---|---|---|
| Any systemd service | The unit fails | A global drop-in, [`service.d/10-notify-failure.conf`](../system/service.d/10-notify-failure.conf), adds `OnFailure=notify-failure@%n.service` to every service. [`notify-failure@.service`](../system/notify-failure@.service) runs [`notify-unit-failure.sh`](../scripts/notify-unit-failure.sh), which posts the unit's status and last 20 log lines. A [second drop-in](../system/notify-failure@.service.d/10-no-recursion.conf) stops the alert unit from triggering itself. Each unit alerts at most once an hour |
| [`homelab-health-check.py`](../scripts/homelab-health-check.py), every 5 minutes ([timer](../system/homelab-health-check.timer)) | A container restart-looping, unhealthy while running, or restarted 3+ times between checks; a container with an `always` or `unless-stopped` restart policy stopped for 15 minutes or more; no successful `homelab-backup` run for 26 hours, or a failed last run; under 10% free on `/` or `/mnt/storage`; the NPM certificate invalid or within 14 days of expiry; CPU temperature at or above 85 °C (fan speeds cannot be read) | Posts each new problem once, with the container's last log lines where relevant, and posts again without a mention when it clears. State is in `/var/lib/homelab-alerts/health-state.json` |
| [`heartbeat.timer`](../system/heartbeat.timer), every 2 minutes, external | The host stops checking in: powered off, crashed, hung, or offline | [`heartbeat.service`](../system/heartbeat.service) pings a Healthchecks.io check with `curl`. The ping URL is in `/etc/heartbeat.env` (root, mode 600; [example](../system/heartbeat.env.example)). The check has a 5-minute period and a 5-minute grace time. Healthchecks.io posts to Discord through its own Discord integration when pings stop and again when they resume, so this is the one alert that works while the host is down. A failed ping, for example during an internet outage, also triggers the generic unit-failure alert |
| Arcane, from Docker's event stream (immediate) | A container killed for running out of memory (`container_oom`), a container dying unexpectedly (`container_died`), a failed health check (`container_unhealthy`), and also auto-heal restarts, available image updates, container updates Arcane performs, new vulnerabilities and prune reports | Arcane's Discord provider (Settings → Notifications), on the same webhook. Turning events on through the API needs the full provider config including the webhook token, which `GET /api/notifications/settings` returns blank. Unhealthy and crash-looping containers can also be reported by the health check above, which checks every 5 minutes |
| [`ours-update-reminder.timer`](../system/ours-update-reminder.timer), every second Monday at 09:30 | Time to update [Ours](#ours) | Runs weekly and skips a run if it posted in the last 13 days. Running the service by hand restarts that period |
| `apcupsd` | The UPS goes on battery, mains returns, the low-battery shutdown starts, USB contact with the UPS is lost or restored, or its battery needs replacing | Hooks in `/etc/apcupsd/` run [`ups-notify.sh`](../scripts/ups-notify.sh) with the event name. Alerts need the router and modem to have power too |
| `smartd` | A SMART warning on any disk | `smartd-runner` runs every script in `/etc/smartmontools/run.d/`; [`20-discord-notify`](../system/smartd-discord-notify) posts the warning, at most once a day per device and warning type. The existing mail to `root` still goes nowhere |

To test: `sudo systemd-run --unit=alert-test /bin/false` should produce an alert within seconds (then `sudo systemctl reset-failed alert-test`). `python3 -I /usr/local/bin/homelab-health-check.py --dry-run` prints what the health check currently sees.
