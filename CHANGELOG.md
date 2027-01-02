# Changelog

A dated record of changes made to the server. Each entry corresponds to one commit in this repository: the commit updates the documentation and configuration copies to match what was changed on the host, and the entry says what was done, why, and how it was verified.

Newest first. Finding numbers refer to [`docs/findings.md`](docs/findings.md).

## 2027-01-02

### Fixed Ours being unreachable from the home network

**Problem.** Ours worked from the internet, but its public address failed on home Wi-Fi. The router's local DNS domain was set to the tailnet's `ts.net` name, and the server has a DHCP reservation. dnsmasq combined the two and answered the server's Funnel name with its LAN address, where Nginx Proxy Manager has no certificate for that name.

**Changed.** On the router, in `/etc/config/dhcp` (previous copy in `/root/bak-2027-01-02/` on the router):

- Local domain set to `lan`.
- The Funnel name is forwarded to the public resolver (`dnsproxy`), because the router otherwise sends `ts.net` to Tailscale's own DNS.

**Verified.**

- The router returns the public Funnel addresses for the name, and the app answers 200 through each IPv4 address. The same request from the server failed before the change.
- Other public names, the service domain and the server's short name still resolve.

**Still open.**

- Confirm on a phone on home Wi-Fi.

## 2027-01-01

### Added a two-weekly reminder to update Ours

**Problem.** Ours is public and built locally, so the weekly image update check does not cover it.

**Changed.**

- [`ours-update-reminder.timer`](system/ours-update-reminder.timer) runs every Monday at 09:30 and posts to Discord with a mention. systemd has no simple two-week schedule, so [the service](system/ours-update-reminder.service) uses the cooldown in `discord-notify.py` (13 days) to skip every other Monday.

**Verified.**

- Simulated seven Mondays against a fake webhook: it posted on every second one. The installed service then posted to the real webhook successfully.

### Added Ours, the first service reachable from the internet

**Problem.** A small self-built web app needed to work on a phone that is not in the tailnet. The ISP uses CGNAT, so port forwarding is not possible, and adding the phone to the tailnet would have given it a route to the whole LAN.

**Changed.**

- New [Compose project](compose/ours/docker-compose.yml) `ours`: one Node container with SQLite, data in `/mnt/storage/ours`. It runs as a normal user with a read-only filesystem and no capabilities. The source is in a private repository.
- Tailscale Funnel forwards public HTTPS to the app on `127.0.0.1:3080`, and to nothing else. The tailnet policy allows Funnel only for this server's tag. On the LAN and tailnet the app is also behind Nginx Proxy Manager.
- [`homelab-backup.sh`](scripts/homelab-backup.sh) has two new steps: a consistent copy of the app's database with its code and `.env`, and its photos as a separate snapshot tagged `homelab-ours`.
- Corrected the pages that said the server has no inbound path from the internet.

**Found while testing, and fixed before or shortly after launch.**

- The app saw every visitor as the Docker gateway, so one stranger's failed sign-ins would have locked everyone out. It now takes the address from the one proxy in front of it and ignores forged ones.
- Password guesses sent at the same moment could get past the limit of 10. Attempts are now counted before the password is checked.

**Verified.**

- Through the public address: pages load with a valid certificate, private data returns 401 when signed out, and repeated wrong passwords are blocked even with forged addresses.
- The new backup steps were restored from a test repository: the photos were identical and the app started from the restored data. A full run of the real backup then succeeded.

**Still open.**

- Updates to the app's base image and packages are manual.

## 2026-12-26

### Set up outgoing email for Vaultwarden

**Problem.** Vaultwarden had no SMTP settings. Inviting a user from the admin page saved the invitation and reported success, but no email was sent.

**Changed.**

- The [Compose file](compose/vaultwarden/docker-compose.yml) now sends mail through Gmail (`smtp.gmail.com:587`, STARTTLS). The address and app password are in the root-only `.env`, and Compose refuses to start the container if either is missing.
- [`set-smtp.sh`](scripts/vaultwarden-set-smtp.sh), kept beside the Compose file on the server, asks for the address and app password, tests the login with Gmail, saves them and recreates the container.
- The Compose copy here now also shows `ADMIN_TOKEN`, which was already set on the server (as an Argon2 hash) but missing from this repository. Added an [`.env.example`](compose/vaultwarden/.env.example).

**Verified.**

- Vaultwarden is healthy, a test email arrived, and the log shows no mail errors. The pending invitation was sent again, and an invitation link was opened about three minutes later.

### Tested restoring the backups, and filled gaps in what they cover (finding 2)

**Problem.** No restore had ever been tested. Vaultwarden's database was copied while in use, which can produce an inconsistent copy, and the Compose files, `.env` files, scripts and systemd units were not backed up.

**Changed.**

- [`homelab-backup.sh`](scripts/homelab-backup.sh) copies Vaultwarden's database with SQLite's online backup API.
- A new `host config` step backs up the Compose directories with their `.env` files, `/usr/local/bin`, systemd units, the UPS, firewall, network, Docker and SSH settings, and the package lists.

**Verified.**

- Restored the latest snapshot to a scratch directory. All nine SQLite databases pass `integrity_check`. Both PostgreSQL dumps loaded into throwaway containers, with the same table counts as the live databases and the same row counts in the tables compared. 40 randomly chosen Immich files were identical to the originals. `restic check` read 15% of the repository and found no errors.
- After the change, a full backup run succeeded. Restoring it gave a valid Vaultwarden database, and six sampled host files matched the live ones.

**Still open.**

- There is still no copy off this machine, which is the main risk left in finding 2.
- The restic password is not in the backup, because it is needed to open it. It must also be stored somewhere other than this server.

### Fixed the thermal watchdog throttling every Python process (finding 15)

**Problem.** At 80 °C the watchdog ran `cpulimit` on every Python process on the host, including fail2ban and Home Assistant, instead of only Immich's machine learning.

**Changed.**

- [`thermal-watchdog.sh`](scripts/thermal-watchdog.sh) now limits the `immich_machine_learning` container to 3 CPUs with `docker update`, and restores all 12 below 75 °C. It clears a leftover limit when it starts, ignores unreadable sensor values, and logs to the journal. The temperature thresholds and the pause at 85 °C are unchanged.

**Verified.**

- Run against simulated temperatures with a stub `docker`: it throttled at 81 °C, cleared at 74 °C, paused at 86 °C and resumed at 64 °C. It has not been tested at real high temperatures.

### Updated the OS packages and six applications

**Changed.**

| Component | From | To |
|---|---|---|
| Navidrome | 0.65.0 | 0.66.0 (fixes nine security vulnerabilities) |
| Immich | 4.0.0 | 4.0.1 |
| n8n | 3.6.8 | 3.7.6 |
| Arcane | 3.4.2 | 3.5.0 |
| LiveSync CLI | 1.0.57 | 1.0.58 |
| Nextcloud | 35.0.3 | 35.0.4, with new AIO images and app updates |
| Ubuntu | | 34 packages, including kernel 7.0.0-56 |

- A backup was taken first and its three snapshots are tagged `keep`. The Navidrome and Immich images were patched in Arcane. Ran a full Navidrome scan, as its release notes ask.

**Verified.**

- All 22 containers are running and healthy where they have a health check, the 14 proxied sites answer, and the health check passes. The Obsidian vault checksums and the Immich asset count are unchanged, and Arcane kept its settings.

**Still open.**

- The host still runs kernel 7.0.0-48. The new one starts at the next reboot.
- The previous application images are kept for rollback until the next update round. n8n and Navidrome migrated their databases, so rolling them back also needs their data restored.

### Set up safe shutdown from the UPS, and checked the server after a power cut

**Problem.** A brief loss of power at about 14:48 took the server down without a shutdown. It was back at 14:50. A UPS (APC Back-UPS XS 1500M) is now connected by USB, but nothing on the host was listening to it, so a longer outage would have ended the same way once the battery ran out.

**Changed.**

- Installed `apcupsd` and pointed it at the USB UPS ([`apcupsd.conf`](system/apcupsd.conf)). The server shuts down when the battery reaches 25% or 10 minutes of estimated runtime, whichever comes first (the defaults were 5% and 3 minutes).
- UPS events (on battery, mains back, shutting down, contact lost or restored, replace battery) go to Discord through [`ups-notify.sh`](scripts/ups-notify.sh).
- Updated [host](docs/host.md), [services](docs/services.md) and [operations](docs/operations.md).

**Verified.**

- `apcaccess status` reports `ONLINE`, 98% charge and about 68 minutes of runtime at 10% load. A short CPU load raised the UPS load to 15%, so the server is on a battery-backed outlet.
- The shutdown path was run with the final `shutdown` command stubbed out: the alert was posted and the right command would have run.
- Outage test: the UPS was unplugged from the wall for 54 seconds. The server stayed up on battery, and `apcupsd` logged the power failure and the return of mains.
- The outage test posted each Discord alert three times. `apcupsd` gives its hooks a read-only stdout, so `discord-notify.py` exited with an error after posting and `ups-notify.sh` retried. The script now sends its output to `/dev/null`. Reproduced against a local stub with the same handles: three posts before the fix, one after.
- After the power cut: ext4 on `/mnt/storage` recovered its journal and is clean, bcache is clean with no dirty data, and SMART shows no media, reallocation or CRC errors. Both PostgreSQL databases completed crash recovery and 14 SQLite databases pass `quick_check`. All 22 containers are running, all 14 proxied sites answer over HTTPS with valid certificates, and no units have failed. Immich restarted three times while its database was recovering, then came up.

**Still open.**

- A full low-battery shutdown, including the UPS cutting its output, has not been tested.
- The BIOS must be set to power on when AC returns, or the server stays off after a UPS shutdown.

## 2026-12-21

### Allowed UniFi syslog through the firewall, and checked the server after a reboot

**Problem.** UniFi OS Server listens for syslog on UDP 5514, but no UFW rule allowed it, so messages from three LAN devices were dropped. Each drop was also logged: about 13,650 kernel log lines between 2026-12-01 and 2026-12-20.

**Changed.**

- Added a UFW rule allowing 5514/udp from the LAN, with the comment `UniFi syslog`.
- Rebooted at 15:10, which completes the package removal below.
- Updated the firewall table in [hardening](docs/hardening.md).

**Verified.**

- The new rule's packet counter shows LAN traffic being accepted, and no 5514 blocks have been logged since it was added.
- The 1 GiB crash-kernel reservation is gone: `crashkernel=` is no longer on the kernel command line.
- After the reboot no systemd units had failed, all 22 containers were running with no restarts, and `homelab-health-check.py` reported "All checks passed". All 13 proxied sites answered over HTTPS with valid certificates.
- Arcane timed out connecting to Docker during boot and then recovered: it recorded the creation and deletion of a test volume.

**Explained.**

- USB port 1-10 has failed to enumerate at every boot since 2026-11-25 (error -71). The cause is the keyboard plugged into it (Obins, USB ID `04d9:8009`), not the server: it does not respond while the server boots, and the kernel gives up after about two seconds. The logs show the same keyboard connecting normally later on 2026-11-25 and 2026-11-27, and other devices working on that port. The error is harmless, but the keyboard may not work at the console after a reboot until it is reconnected.

### Removed unused host packages and services

**Problem.** Several Ubuntu Server defaults ran or were installed with nothing using them. `kdump-tools` reserved 1 GiB of the 30 GiB of RAM for crash dumps (`crashkernel=`, with no kernel panic in the logs) and added 11 s to boot. `snapd` ran at boot and on timers with no snaps installed. `upower` ran on a machine with no battery, and `apport` prepared crash reports for Canonical. All containers were checked too: each runs a different service, so none was removed.

**Changed.**

- Purged `snapd`, `open-vm-tools`, `cloud-init`, `upower`, `kdump-tools` and `apport`, plus 29 libraries and tools that only they used (`kexec-tools`, `makedumpfile`, `crash`, `cloud-init-base`, `python3-apport`, `usbmuxd` and others).
- This also removed the `ubuntu-server` and `ubuntu-server-minimal` meta-packages. The 46 packages they still pulled in are marked as manually installed, so a later `apt autoremove` cannot remove them. fwupd's libraries (`libjcat1`, `libflashrom1`, `json-glib`, `libftdi1`, `freeipmi`, `snmp`) and `gdisk` were also marked as manually installed and kept.
- Ran `update-grub`: the generated config no longer has `crashkernel=`, so the 1 GiB is freed at the next reboot.
- Disabled `lvm2-monitor` (no LVM volumes), removed an empty orphaned Docker volume left by the PostgreSQL upgrade, and cleared apport's stale failed state.
- Updated [host](docs/host.md).

**Verified.**

- `apt-get -s autoremove` has nothing left to remove. `/snap` and `/var/lib/snapd` are gone. `systemctl --failed` lists no units.
- All containers keep running. `homelab-health-check.py --dry-run` reports no problems.

**Still open.**

- The 1 GiB crash-kernel reservation remains until the next reboot. (Done the same day, see the entry above.)

### Switched backup retention to 7 daily, 4 weekly and 6 monthly snapshots (finding 2)

**Problem.** `restic forget --keep-last 3` kept three snapshots per group, so the repository went back about three days. After today's pre-update copies were deleted, the snapshots from 2026-12-21 00:00 were the only way to roll back today's updates, and they would have been pruned on 2026-12-23.

**Changed.**

- [`homelab-backup.sh`](scripts/homelab-backup.sh) now prunes with `restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --keep-tag keep --prune`, which is step 5 of finding 2. As before, pruning is skipped after any failed step.
- Snapshots tagged `keep` are never pruned. `--keep-daily` keeps only the newest snapshot of each day, so on its own it would have dropped the 00:00 pre-update snapshots in favour of today's manual runs. Tagged them `keep`: `1215d149` (daily), `b68c8f6b` (music) and `7842e468` (Immich).
- Updated [storage and backups](docs/storage-and-backups.md) and [finding 2](docs/findings.md).

**Verified.**

- A dry run of the new policy kept all three tagged snapshots.
- A manual run of `homelab-backup.service` finished with "all steps ok". The new prune removed only the superseded 14:51 snapshot in each group, leaving 9 snapshots: 2026-12-20 21:10, the tagged 00:00 ones, and 14:58.

**Still open.**

- The `keep` tags pin today's pre-update snapshots indefinitely. Remove them with `restic tag --remove keep` once the updates have proven themselves.
- The rest of finding 2 is still open: there is no off-host copy, and no restore has been tested.

### Deleted the November and 2026-12-12 pre-update backups

**Changed.**

- Deleted every remaining copy in `/mnt/storage/backups` (about 585 MB). These were Immich database dumps and copies from 2025-11-25, copies taken before the LiveSync 1.0.52, n8n 2.49.6 and Nextcloud AIO updates, the pre-patch Vaultwarden data, and the `pre-update-2026-12-12` folder. The folder is now empty.

**Still open.**

- The only backups left are the restic snapshots. With `--keep-last 3` ([finding 2](docs/findings.md)), the repository goes back only to 2026-12-20. The pre-update snapshots from 2026-12-21 00:00 will be pruned by the run on 2026-12-23. After that, today's updates can no longer be rolled back from a backup.

### Deleted today's pre-update backups

**Changed.**

- Deleted `/mnt/storage/backups/pre-update-2026-12-21/` (814 MB): the copies taken before today's updates of CouchDB, Home Assistant, Vaultwarden, n8n, LiveSync, Arcane and Immich, including the two Immich database dumps and Postgres folder copies.

**Verified.**

- An on-demand run of `homelab-backup.service` finished with "all steps ok" (snapshot `5f8568f1`). Its Immich dump is from PostgreSQL 19.0, ends with "dump complete" and holds all 5,055 assets.

**Still open.**

- Rolling back any of today's updates now restores from restic. The `homelab-daily`, `homelab-music` and `homelab-immich` snapshots from 2026-12-21 00:00 were taken before the updates, and `--keep-last 3` prunes them on 2026-12-23.
- Also deleted the `.bak-2026-12-21-*` copies of the Immich Compose and `.env` files, and the six `.bak-2026-11-25*` copies left from the first Arcane patch round.

### Deleted the Immich rollback copies

**Changed.**

- Deleted the old PostgreSQL 14 cluster, `/mnt/storage/immich/postgres/14.bak` (401 MB), after checking that Postgres runs from `data/19`.
- Deleted the rollback images `ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0-patched`, `ghcr.io/immich-app/postgres:19-vectorchord1.5.0-upgrade`, `valkey/valkey:9-patched-pre-v4`, `immich-server:v3.4.2-patched` and `immich-machine-learning:v3.4.2-patched`. No container used them.
- Deleted the unpatched upstream images pulled only as bases for the Arcane patches: `immich-server:v4.0.0`, `immich-machine-learning:v4.0.0`, `valkey/valkey@sha256:3add1a33…` and `postgres:19-vectorchord1.5.0`. Only the `-patched` images remain.

**Verified.**

- All four Immich containers stayed healthy, and the API through NPM still reports 4.0.0.

**Still open.**

- A rollback now restores from `/mnt/storage/backups/pre-update-2026-12-21/` (the `pg_dump` files and Postgres folder tarballs) and needs the old images pulled and patched again.

### Upgraded Immich's PostgreSQL from 14 to 19

**Problem.** Immich's database ran PostgreSQL 14, which is end-of-life upstream. Immich v4 supports it, but plans to deprecate versions below 18 in v5, and v4 ships a migrator image for the upgrade.

**Changed.**

- Read the migrator's scripts (`immich-docker-entrypoint.sh`, `major-upgrade.sh`) before running it. With the volume still mounted at `/var/lib/postgresql/data`, it creates the new cluster in `data/19`. It removes the `vchord` extension, and with it `clip_index` and `face_index`, from the old cluster, runs `pg_upgrade` in copy mode, and moves the old cluster into `data/14.bak`. The embeddings are kept, because they use pgvector types.
- With Immich running, took a fresh `pg_dump` (`immich-v4.0.0-pg14-db.sql`, ends with "dump complete"). Then, with the stack stopped, copied the Postgres folder (`immich-v4.0.0-pg14-postgres-dir.tgz`), both to `/mnt/storage/backups/pre-update-2026-12-21/`. Kept `docker-compose.yml.bak-2026-12-21-pg14` beside the stack.
- Ran the database once on `ghcr.io/immich-app/postgres:19-vectorchord1.5.0-upgrade`. The upgrade took about 15 seconds.
- Patched upstream's v4.0.0 pin `ghcr.io/immich-app/postgres:19-vectorchord1.5.0` in Arcane as `19-vectorchord1.5.0-patched`, switched [the Compose file](compose/immich/docker-compose.yml) to it, and started the stack. The volume mount is unchanged.
- Updated [services](docs/services.md).

**Verified.**

- Patched image: from 132 fixable vulnerabilities to 66, all in language packages. One is critical: CVE-2025-68121 in the Go standard library built into `gosu`, a crypto/tls flaw that does not apply, since `gosu` makes no TLS connections. The `sh.copa.patch.origin.digest` label matches the upstream amd64 manifest.
- The server reports PostgreSQL 19.0, `vchord` 1.5.0 and `vector` 0.8.1. At startup Immich recreated the VectorChord extension and rebuilt `clip_index` and `face_index`.
- Same counts before and after: 5,055 assets, 3,969 smart-search embeddings, 1,775 face embeddings, 77 people, 2 albums. A similarity query uses `Index Scan using clip_index`.
- All four containers are healthy. Through NPM the web UI answers 200 and the API reports 4.0.0.

**Still open.**

- The old cluster in `/mnt/storage/immich/postgres/14.bak` (401 MB) and the `14-vectorchord0.4.3-pgvectors0.2.0-patched` image are kept for rollback. Rolling back means deleting `19/`, moving the contents of `14.bak` back, switching to the old image, and recreating the `vchord` extension and indexes. Restoring the folder tarball is simpler.

### Upgraded Immich to v4.0.0

**Problem.** The server ran Immich v3.4.2. v3.4.3 fixed a critical remote-code-execution bug through exiftool that an upload can trigger, and v4.0.0, which includes that fix, was out.

**Changed.**

- Read the v4.0.0 release notes and [migration guide](https://immich.app/blog/v4-migration). Postgres 19 is optional in v4: VectorChord 0.4.3 meets the new 0.4 minimum, so the database stays on Postgres 14 for now. The iPhone app is on v4, and v4 servers only support v3 and v4 apps.
- Backed up the database to `/mnt/storage/backups/pre-update-2026-12-21/`: a `pg_dump` (`immich-v3.4.2-db.sql`, ends with "dump complete") and, with the stack stopped, the Postgres data folder (`immich-v3.4.2-postgres-dir.tgz`). Also kept `docker-compose.yml.bak-2026-12-21-v3.4.2` and `.env.bak-2026-12-21-v3.4.2` beside the stack.
- Pulled `immich-server:v4.0.0`, `immich-machine-learning:v4.0.0` and upstream's new Valkey pin `valkey/valkey:9@sha256:3add1a33…` (9.1.2 → 9.1.3), and patched each in Arcane (report mode) as `v4.0.0-patched` and `valkey:9-patched`. The previous patched Valkey image is kept as `valkey:9-patched-pre-v4` for rollback.
- [Compose file](compose/immich/docker-compose.yml): set `IMMICH_VERSION=v4.0.0`, set `MACHINE_LEARNING_MODEL_REVISION: v2` explicitly (v4's new default, and already in upstream's v3 Compose file), and mounted `./cache` (NVMe) at `/cache` in the server, as the migration guide recommends.
- Updated [services](docs/services.md), including the upgrade procedure for the patched images and the stale Immich version in the overview table.

**Verified.**

- Patched images: the server went from 124 fixable vulnerabilities to 103 and ML from 128 to 38. Valkey went from 79 to 0. What remains is in language packages, which Copa cannot patch. Each `sh.copa.patch.origin.digest` label matches the upstream amd64 manifest.
- 14 database migrations ran, including `KeepClipModelForExistingInstances`, which keeps the existing search model. All four containers are healthy. Through NPM the web UI answers 200 and `/api/server/version` reports 4.0.0. The new security headers (CSP, `X-Frame-Options`) are sent.
- 5,055 assets and 3,969 smart-search embeddings, the same as in the pre-upgrade dump. The ML service downloaded the v2 export of `ViT-B-32__openai` and returned a 512-dimension text embedding.
- Stopping the stack on purpose sent no Arcane crash alerts.

**Still open.**

- At startup the API and job processes both try to register the built-in plugin, so one logs a duplicate-key error on `plugin_name_uq`. The plugin then loads normally.
- Both NPM and Immich now send `Strict-Transport-Security`, with different max-ages. This is harmless.

### Deleted the images replaced by today's updates

**Changed.**

- Deleted `couchdb:3.5.3-patched`, `homeassistant/home-assistant:2026.12.2-patched`, `vaultwarden/server:1.37.5-patched`, `n8nio/n8n:3.5.6`, `ghcr.io/vrtmrz/livesync-cli:1.0.54-cli` and `getarcaneapp/manager:v3.3.1`. No container used them. Also deleted the unpatched `homeassistant/home-assistant:2026.12.3`, which was pulled only as the base for the Arcane patch, as was done for the other originals on 2026-11-25. This frees about 2 GB on `/`: most of their layers are shared with the new images.

**Verified.**

- None of the six tags is left in `docker images`, and every container is still running with no unhealthy ones.

**Still open.**

- A rollback now means pulling the old image again, re-patching it in Arcane if it was patched, and restoring the matching backup from `/mnt/storage/backups/pre-update-2026-12-21/`. The n8n database migration is one-way, so n8n also needs its data restored.

### Turned on Arcane's out-of-memory, crash and health-check alerts

**Problem.** Arcane v3.4.0 added Discord notifications for containers killed for running out of memory, containers that die, and failing health checks. They are off by default.

**Changed.**

- Turned on the `container_oom`, `container_died` and `container_unhealthy` events of Arcane's Discord provider. The provider config was saved through the API with the token re-read from `/etc/discord-notify.env`, because the API returns it blank. The five existing events stay on.
- Added Arcane to the [alerts table](docs/services.md#alerts).

**Verified.**

- Ran three throwaway containers: one exiting with code 1, one OOM-killed at a 16 MB memory limit, and one whose health check always fails. Arcane recorded `container.die`, `container.oom` and `container.unhealthy` events and logged a successful Discord send for each, plus one for auto-heal restarting the unhealthy container. The test containers and the `alpine` image were removed afterwards.

**Still open.**

- Arcane's alerts overlap with `homelab-health-check.py` for unhealthy and restart-looping containers, so one problem can be reported twice: by Arcane immediately and by the health check within 5 minutes.

### Updated Arcane to v3.4.2

**Problem.** This week's update check reported Arcane v3.3.1 → v3.4.2. v3.4.0 adds metrics history, threshold alerts, Compose revision history, automatic image patch refresh and deploy, and more notification events. It also hardens API keys, WebSocket origins, webhooks and project file access.

**Changed.**

- Read the release notes for v3.3.2 to v3.4.2. They list no breaking changes. API keys are now bound to their own environment; the key used here belongs to the local environment.
- Saved the settings through the API, stopped Arcane, and backed up the `homelab-core_arcane_data` volume and `arcane.env` to `/mnt/storage/backups/pre-update-2026-12-21/` (root, mode 600).
- Changed the tag in [the homelab-core Compose file](compose/homelab-core/docker-compose.yml) and recreated the container. Arcane migrated its SQLite database from version 130 to 146.
- Updated the version in [services](docs/services.md).

**Verified.**

- Arcane logs version 3.4.2, and its first image check finished with "31 checked, 0 errors". The UI answers 200 through NPM. The API key still works for settings and patch records.
- All 121 settings that existed before are unchanged, including the auto-update exclusions, the nightly vulnerability scan, the update gate and the prune schedule. The release adds 25 settings with default values. Automatic image patching is off (`imageAutoPatchRefresh`, `imageAutoPatchDeploy` and `imageAutoPatchApproval` are `false`), and metric alerts are off.
- The Discord notification provider is still enabled with its five events.

**Still open.**

- Arcane now logs a warning that it can't watch `/mnt/storage/vaultwarden/data`. That directory is root-only (mode 700) on purpose, so the warning is expected.
- Metric alerts are not turned on.

### Updated n8n to 3.6.8 and the LiveSync CLI to 1.0.57

**Problem.** This week's update check reported n8n 3.5.6 → 3.6.8 and `livesync-cli` 1.0.54 → 1.0.57. Neither image is patched in Arcane: n8n uses a hardened base that Copa cannot patch, and `livesync-cli` runs the upstream image.

**Changed.**

- Read the release notes. n8n 3.6.x lists no breaking changes. The only entry in n8n's breaking-changes file is unreleased and concerns `N8N_SCHEDULER_*` settings, which this server doesn't set. LiveSync 1.0.55 to 1.0.57 restructure start-up and add a guard that asks before recording many missing files as deleted. 1.0.55 asks that any initial Fetch be finished first, and none was running.
- With both containers stopped, backed up `/mnt/storage/n8n` (`n8n-3.5.6-full.tgz`) and the LiveSync `cli-db/` and `vault/` (`livesync-cli-db-vault.tgz`) to `/mnt/storage/backups/pre-update-2026-12-21/` (root, mode 600). The n8n database migration is one-way, so a rollback means restoring that tarball with the 3.5.6 image.
- Changed the tags in [the n8n Compose file](compose/n8n/docker-compose.yml) and [the LiveSync Compose file](compose/obsidian-livesync/docker-compose.yml), then pulled and recreated both containers.
- Fixed the Compose paths for n8n, Immich and Nextcloud in [operations](docs/operations.md), [services](docs/services.md), [storage and backups](docs/storage-and-backups.md) and [findings](docs/findings.md). The docs said `~/n8n`, `~/immich` and `~/nextcloud`, but the projects run from `~/homelab/n8n`, `~/homelab/immich` and `~/homelab/nextcloud`. Also updated the versions in services.

**Verified.**

- n8n ran its database migrations, logged "Recorded version change: 3.5.6 -> 3.6.8", is healthy, `/healthz` answers `{"status":"ok"}`, and the "Rocketbook → Obsidian" workflow is still active.
- `livesync-cli` started without the legacy-state error, finished its initial replication and logged "LiveSync active". It is healthy. Checksums of the 839 vault files (excluding `.obsidian/`) are identical before and after the update.

**Still open.**

- n8n logs that the internal Python task runner can't start because the image has no Python. This doesn't affect JavaScript Code nodes; Python Code nodes would need an external runner.
- The previous images are kept for rollback until the next update round.

### Updated Vaultwarden to 1.38.0

**Problem.** Vaultwarden 1.38.0 (released 2026-12-20) fixes two security advisories, both medium severity: admin panel role changes (GHSA-mjm7-vhfm-hjp7) and account recovery enrollment (GHSA-9f85-5g8x-mrr8). The server ran the Arcane-patched 1.37.5.

**Changed.**

- Read the release notes. No configuration change is needed for a single-user server. Clients must be 2026.12.0 or newer for this release, and accounts upgraded to the new V2 encryption need clients from 2026.10.1 on.
- Stopped the container and backed up `data/` to `/mnt/storage/backups/pre-update-2026-12-21/vaultwarden-data.tgz` (root, mode 600).
- Upstream `vaultwarden/server:1.38.0` has no fixable vulnerabilities, and Arcane's patch refused it ("no OS package updates available for this image"). Like CouchDB, it runs the upstream image: [its Compose file](compose/vaultwarden/docker-compose.yml) now uses `vaultwarden/server:1.38.0` without `pull_policy: never`.
- Added `vaultwarden` to Arcane's `autoUpdateExcludedContainers`, so updates stay manual.
- Updated the version in [services](docs/services.md).

**Verified.**

- The backup's `db.sqlite3` passes `PRAGMA integrity_check` and holds 1 user and 73 items.
- The container is healthy and logs version 1.38.0 with no errors. Through the reverse proxy, the web vault answers 200 and `/api/alive` answers.

**Still open.**

- The `vaultwarden/server:1.37.5-patched` image is kept for rollback until the next update round.

### Updated CouchDB to 3.5.4 and Home Assistant to 2026.12.3

**Problem.** This week's [update check](docs/services.md#image-update-check) reported patch releases for two of the Arcane-patched images: CouchDB 3.5.3 → 3.5.4 and Home Assistant 2026.12.2 → 2026.12.3.

**Changed.**

- Backed up `couchdb-data/`, `couchdb-etc/` and the Home Assistant `config/` to `/mnt/storage/backups/pre-update-2026-12-21/` (root, mode 600).
- **Home Assistant:** pulled `2026.12.3`, patched it in Arcane (Copa, report mode) as `2026.12.3-patched`, and switched [its Compose file](compose/homeassistant/docker-compose.yml) to it.
- **CouchDB:** upstream `couchdb:3.5.4` has no fixable vulnerabilities, and Arcane's patch refused it ("no OS package updates available for this image"). It runs the upstream image, like `livesync-cli`. The Java (jackson) CVEs left in 3.5.3 are fixed in 3.5.4. [Its Compose file](compose/obsidian-livesync/docker-compose.yml) now uses `couchdb:3.5.4` without `pull_policy: never`.
- Added `couchdb` to Arcane's `autoUpdateExcludedContainers`. The local `-patched` tag used to keep Arcane's 05:00 auto-update away from it, and the upstream tag no longer does, so updates stay manual.
- Updated the versions in [services](docs/services.md), including the LiveSync CLI version (1.0.54), which was out of date.

**Verified.**

- Arcane's Trivy scans: upstream HA 2026.12.3 has 1,343 fixable vulnerabilities (1,271 in OS packages, 13 critical). The patched image has 72, all in Python packages, which Copa cannot patch. Its `sh.copa.patch.origin.digest` label matches the amd64 manifest of `homeassistant/home-assistant:2026.12.3`. Upstream CouchDB 3.5.4 has 0; the 3.5.3-patched image it replaces had 30.
- Both containers are healthy. CouchDB answers version 3.5.4 and still holds the `obsidiannotes` database. `livesync-cli` stayed healthy and keeps replicating against it. HA reports 2026.12.3 and logged no errors after starting.

**Still open.**

- The previous images (`couchdb:3.5.3-patched`, `home-assistant:2026.12.2-patched`) are kept for rollback until the next update round.

### Fixed the weekly image update check timing out on Immich's tags

**Problem.** `image-update-check.service` failed on 2026-12-21 with `Result: timeout`, killed at its 10-minute limit, so no update report was posted. Its run time had been growing each week: 2 minutes on 2026-12-07, 3 minutes on 2026-12-14. Almost all of it went to listing the tags of `ghcr.io/immich-app/immich-machine-learning`, which has about 245,000 tags (one per commit and variant): 245 requests of 1,000 tags each, plus 36 for `immich-server`. That many requests made GHCR answer `429 Too Many Requests`, and each 429 cost a 30 s back-off. A traced dry run took 400 to 520 s, with 8 back-offs.

**Changed.**

- [`image-update-check.py`](scripts/image-update-check.py) lists GHCR tags starting at the running tag. GHCR lists tags oldest first and pages with `last=<tag>`, so this returns only the tags pushed since. GHCR answers an unknown tag with an empty list, so an empty answer is followed by a full listing, which keeps a deleted or retagged release from hiding updates.
- Documented this in [services](docs/services.md#image-update-check).
- Cleared the unit's failed state with `systemctl reset-failed`.

**Verified.**

- Traced dry run: 67 requests (11 pages for `immich-machine-learning`, 2 for `immich-server`), no 429s, 28 s in total. The report has the same 8 updates as the old version's report, including Immich v3.4.3 and v4.0.0.
- For a tag GHCR doesn't have, the fallback lists all 135 `livesync-cli` tags and finds the same 3 newer releases.
- Installed to `/usr/local/bin`. `systemctl start image-update-check.service` finished in 28 s with `Result=success` and posted this week's report to Discord. `systemctl --failed` lists no units.

**Still open.**

- Updates the report lists: Immich v4.0.0 (major version), n8n 3.6.8, Arcane v3.4.2, livesync-cli 1.0.57-cli, CouchDB 3.5.4, Home Assistant 2026.12.3, Vaultwarden 1.38.0. None were applied.

## 2026-12-20

### Retry transient ListenBrainz failures in Discover Weekly

**Problem.** `discover-weekly.service` failed on 2026-11-30 and 2026-12-14 and worked on 2026-12-07, so those weeks got no playlist. Both failures were one-off problems on ListenBrainz's side: a TLS connection dropped mid-handshake (`SSLEOFError`), then a reply that was not JSON (`JSONDecodeError`). The script stopped at the first failed request. A separate stale failure was also listed: `notify-failure@heartbeat.service` had failed on 2026-12-03, during the same DNS outage that failed the heartbeat it was reporting. The heartbeat has run cleanly since.

**Changed.**

- `http_json` in [`discover-weekly.py`](scripts/discover-weekly.py) retries GET requests up to 3 times, after 30, 60 and 120 s, on network errors, timeouts, 5xx/429 responses and non-JSON bodies. Other HTTP errors (the callers handle slskd 404s themselves) are raised at once. POSTs are never retried, so slskd never gets a search or download twice.
- Cleared the failed state of both units with `systemctl reset-failed`.

**Verified.**

- Against a local test server: a non-JSON reply then a 502 is retried until it succeeds, a 404 is raised with no retry, a server that stays at 503 is tried 4 times, a POST is tried once, and a refused connection gives up after 3 retries.
- A live `--dry-run --count 3` with the service's settings read the Weekly Exploration playlist and the recommendations from ListenBrainz and found sources for all 3 songs in slskd. Exit code 0.
- `systemctl --failed` lists no units.

**Still open.**

- The week of 2026-12-14 has no Discover Weekly songs. The next scheduled run, on 2026-12-21, starts a new week.

### Added the Immich photo library to the nightly backup (finding 2)

**Problem.** Only Immich's database was backed up. The photo and video library, the only irreplaceable bulk data on the server, was in no backup at all. The cache SSD fault earlier the same day showed how exposed it was.

**Changed.**

- [`homelab-backup.sh`](scripts/homelab-backup.sh) backs up the Immich library in place as a separate restic snapshot tagged `homelab-immich`. It includes `library/` (originals), `upload/`, `profile/` and `backups/` (Immich's own database dumps). `thumbs/` and `encoded-video/` (3 GB) are left out, because Immich regenerates them from the originals.
- The music library step and the new step share one function, `library_backup`, with the same 20 GB free-space guard on the NVMe.
- Updated [storage and backups](docs/storage-and-backups.md) (diagram, steps, coverage) and finding 2.

**Verified.**

- A manual run finished with "all steps ok". The first Immich snapshot (`8da2a519`) holds 9,486 files, 15.6 GiB, and took 13 minutes. Later runs only add new files.
- `restic check` reports no errors. A randomly picked photo restored from the snapshot is byte-identical to the original (`cmp`).
- The NVMe has 133 GB free afterwards.

**Still open.**

- Every copy is still on the same machine, and the repository shares the NVMe with the OS. An off-host repository is the main part of finding 2 that remains.

### Recovered the data filesystem after a cache SSD timeout, and fixed the UniFi backup path (finding 21)

**Problem.** Immich was crash-looping and `homelab-backup.service` was failing. These were two separate faults:

- At 02:42 the bcache cache SSD stopped responding for about 35 seconds. bcache was in writeback mode with dirty data on the SSD, so it detached the cache, and ext4 on `/mnt/storage` aborted its journal and went read-only. Immich's Postgres restarted on every I/O error. The other services on `/mnt/storage` could not write either.
- The backup had failed every night since 2026-12-14 on one step, "unifi autobackups". UniFi OS Server recreated its `uosserver_var_lib_unifi` volume empty on 2026-12-13, and its scheduled backups live in `uosserver_data/_data/unifi/data/backup/autobackup`. Every other step kept succeeding, including the 00:00 run before the SSD fault.

**Changed.**

- Stopped the 11 containers with data on `/mnt/storage` and unmounted it. Re-registered `sda` (cache) and then `sdb` (backing) with bcache. The cache journal replayed ("129 keys in 19 entries") and `bcache0` reattached to the same cache set.
- Set the cache mode to `writethrough` and waited for the state to reach `clean`. The new mode is in the backing device's superblock, so it persists.
- Ran `e2fsck -f -p` on `/dev/bcache0`. It replayed the journal and fixed the filesystem. Remounted read-write and started the containers.
- Pointed `UNIFI_BACKUPS` in [`homelab-backup.sh`](scripts/homelab-backup.sh) at the new path. The previous script is kept at `/usr/local/bin/homelab-backup.sh.bak-2026-12-20`.
- Updated the bcache sections of the README, [architecture](docs/architecture.md) and [storage and backups](docs/storage-and-backups.md) docs.

**Verified.**

- A second `e2fsck -f -n` pass exits 0. `lost+found` is empty, and the directory that returned I/O errors (Immich's Postgres data) reads normally.
- Postgres ran normal crash recovery and came up healthy. A full `pg_dump` of the Immich database succeeds, and it holds 5,053 assets.
- All containers are healthy. No new ext4 or bcache errors in the kernel log.
- A manual run of `homelab-backup.service` finished with "all steps ok", including "unifi autobackups".

**Still open.**

- Why the SSD hung. SMART is clean and its self-test that night passed (finding 21, step 4).
- The Immich photo library and the rest of `/mnt/storage` still have no off-machine backup (finding 2).

## 2026-12-12

### Container updates and re-patching: Arcane, n8n 3.x, Home Assistant, Navidrome, SnapOtter, LiveSync CLI, Nextcloud AIO

**Problem.** The Monday image update checks on 2026-11-30 and 2026-12-07 listed six pending releases, among them Arcane security fixes and the Home Assistant 2026.12.2 security release. n8n's 3.x line had left early access: GitHub's latest release and Docker Hub's `stable` tag are both 3.5.6, which was the condition for leaving 2.49.6. Arcane's nightly scans also showed new glibc and OpenSSL CVEs with Debian fixes in images that had been patched on 2026-11-25.

**Changed.**

- Version updates. The Copa-patched ones were scanned, patched in report mode and scanned again before the switch:

  | Service | From | To |
  |---|---|---|
  | Arcane | v3.1.1 | v3.3.1 (OIDC, agent and project-path hardening) |
  | n8n | 2.49.6 | 3.5.6 (one-way database migration) |
  | Home Assistant | 2026.11.3-patched | 2026.12.2-patched |
  | Navidrome | 0.64.2-patched | 0.65.0-patched |
  | SnapOtter | 2.3.0-patched | 2.4.0-patched |
  | LiveSync CLI | 1.0.52-cli | 1.0.54-cli |
  | Nextcloud AIO | images refreshed through the mastercontainer, two passes | Nextcloud stays on 35.0.3 |

- Re-patched on the same version, rebuilt from the upstream base in report mode: CouchDB 3.5.3, Vaultwarden 1.37.5, slskd 0.26.2, Immich machine learning v3.4.2, plus Immich's Valkey and Postgres from the digests pinned in upstream v3.4.2's compose file.
- Backups first, in `/mnt/storage/backups/pre-update-2026-12-12/`: Home Assistant config, LiveSync `cli-db/` and `vault/`, all of `/mnt/storage/n8n` (taken with n8n stopped), an Immich `pg_dumpall`, a Vaultwarden backup and data tar, and a Nextcloud `pg_dump` plus data tar.
- The unpatched base images were deleted again after patching. The previous versions' images were deleted later the same day, at the user's request, so a rollback means pulling the old tag again (and re-patching it, for the patched services). The backups above stay.

**Verified.**

- Every container is healthy, and every NPM proxy host answers.
- Navidrome, Arcane and n8n ran their database migrations cleanly. n8n logs "Recorded version change: 2.49.6 -> 3.5.6".
- LiveSync logs "LiveSync active". Immich answers `/api/server/ping`. Home Assistant logged no errors at startup.
- Both database dumps contain "dump complete". The Vaultwarden backup passes `PRAGMA integrity_check`.
- Arcane's scans of the running images found 0 critical and 0 high in Navidrome, Vaultwarden, slskd, Valkey, n8n, LiveSync CLI, Arcane and the rescanned AIO images. Home Assistant went from 13 critical / 212 high in the base image to 0 / 30.

**Still open.**

- The Rocketbook workflow's IMAP trigger fails to activate because Gmail rejects the stored app password (`AUTHENTICATIONFAILED`). The upgrade did not cause this: a direct IMAP login with the same credential fails too. A new app password has to go into the "IMAP account" credential.
- Some CVEs are left that Copa cannot fix, because they sit in application dependencies, not OS packages:
  - Immich Postgres, 4 critical: Go stdlib 1.18 in a bundled binary.
  - Immich machine learning, 2 critical: Python `anyio` and `certifi`.
  - Immich server, 69 high.
  - NPM, 46 high.
  - CouchDB, 11 high: `jackson-databind`.

  These wait for upstream releases.
- n8n logs that the internal task-runner mode is deprecated. It still works.

## 2026-11-27

### Stopped self-testing the NVMe after repeated host freezes (finding 20)

**Problem.** The host had frozen hard four times since 2026-11-04, each time 1 to 2 minutes after smartd's scheduled short self-test started (02:27 to 02:30, plus once at 20:23 for a missed test). The journal stops with no shutdown sequence each time. The SATA disks finished every short test. The Sabrent NVMe's self-test log has no short test at all. After the power cycles the firmware kept changing the boot order, and it still had a `Windows Boot Manager` entry although no disk has a Windows install.

**Changed.**

- [`smartd.conf`](system/smartd.conf): added an explicit `/dev/nvme0 -d nvme -a ...` line with no `-s` schedule above `DEVICESCAN`. The NVMe is still monitored and alerts still go to Discord, but it is no longer self-tested. The original is kept at `/etc/smartd.conf.bak-2026-11-27`.
- Deleted the stale `Boot0000 Windows Boot Manager` EFI entry. The boot order is now `Ubuntu, KINGSTON (BBS), ST4000DM000 (BBS)`.
- Re-ran `homelab-backup.service`. Its run at boot had failed because the immich and nextcloud Postgres instances were still starting.

**Verified.**

- `smartd -q showtests` schedules tests only for `/dev/sda` and `/dev/sdb`. After restart smartd logs `/dev/nvme0, duplicate, ignored` for DEVICESCAN and "Monitoring 2 ATA/SATA, 0 SCSI/SAS and 1 NVMe devices".
- `efibootmgr` no longer lists Boot0000.
- The backup re-run finished with "all steps ok".
- The first test is tonight's 02:00 run. The host should stay up through it.

**Still open.** Turning off CSM in the BIOS (so the BBS entries stop coming back) and setting the BIOS clock to UTC (it was 5 hours fast on this boot) both need hands-on access.

**Firmware checked.** A firmware update for the NVMe was looked into and deferred: newer versions exist, but none claims to fix freezes, they install only from Windows, and they may wipe the drive. Details are in finding 20, step 4.

## 2026-11-26

### Excluded livesync-cli from Arcane's auto-update

**Changed.** Added `livesync-cli` to `autoUpdateExcludedContainers`, next to the seven Nextcloud AIO containers. Every livesync-cli change, including a same-tag rebuild, now goes through the manual procedure: stop the daemon, back up `cli-db/` and `vault/`, then update. That leaves n8n and Arcane itself as the only containers auto-update can touch.

**Verified.** Arcane's settings list `livesync-cli` among the excluded containers.

### Turned on Arcane's auto-update

**Changed.**

- Turned on `autoUpdate` and moved `autoUpdateInterval` from midnight to `0 5 * * *`. It runs after the midnight vulnerability scan and the 04:00 prune.
- Added the seven `nextcloud-aio-*` containers to `autoUpdateExcludedContainers`. The AIO mastercontainer creates and updates those itself, and Arcane recreating them would leave AIO managing containers it didn't create.

**What it can update.** From the v3.1.1 source (`internal/updater/service.go`):

- It acts only on images whose hourly update check found a new build of the same tag, which is a digest update. It never moves to a different version.
- It skips services with `pull_policy: never` or a `build:` section, which covers every Arcane-patched image. It also skips containers excluded by name or opted out by label.
- That leaves same-tag rebuilds of `n8nio/n8n:2.49.6`, `livesync-cli:1.0.52-cli` and Arcane itself (`getarcaneapp/manager:v3.1.1`). Arcane updates itself through its CLI self-updater.
- The update gate (0 fixable criticals) scans each new image first, and each update posts a container-update notification to Discord.

**Verified.**

- Arcane's settings and job list show auto-update enabled, with its next run at 05:00 and the AIO containers excluded.
- A dry run (`POST /agents/0/updater/run` with `dryRun`) completed successfully and found nothing pending.

### Turned on Arcane's container update notifications

**Changed.** Turned on the `container_update` event on Arcane's Discord provider, so all five events are now on: image updates, container updates, vulnerability summaries, prune reports and auto-heal. The webhook token was re-read from `/etc/discord-notify.env`. In the v3.1.1 source the event is sent by Arcane's updater (`internal/updater/service.go`), so it only fires when Arcane itself updates a container. That means an update started from its UI, since auto-update is off and the update gate applies. Updates done from the shell with `docker compose` don't trigger it.

**Verified.**

- Arcane's notification settings show all five events enabled.
- Arcane has no test type for container updates, so its generic test was used to confirm the re-saved provider still delivers. It reported "Test notification sent successfully".

### Added a healthcheck to livesync-cli

**Problem.** `livesync-cli` was the one service left without a healthcheck. It has no HTTP endpoint, and its files don't change while it is idle, so a hung daemon would have gone unnoticed by auto-heal and `homelab-health-check`.

**Changed.** Added a healthcheck in [compose](compose/obsidian-livesync/docker-compose.yml) that passes if the container has an `ESTABLISHED` or `TIME_WAIT` TCP socket to port 5984, read from `/proc/net/tcp` and `tcp6` with the image's own `node`. The daemon opens a short connection to CouchDB about once a minute, and Linux keeps `TIME_WAIT` for 60 s, so a socket is present while the daemon is syncing. Settings: interval 60 s, timeout 10 s, 3 retries, 120 s start period. It goes unhealthy after about 3 minutes with no CouchDB traffic. A CouchDB outage also marks it unhealthy, and CouchDB has its own check.

**Verified.**

- Run by hand, the probe passed inside the running daemon (exit 0) and failed in a fresh container from the same image with no traffic (exit 1).
- After recreation the daemon reached "LiveSync active" with no legacy-state error and turned `healthy`.
- Five consecutive checks, one a minute, all passed.

### Updated livesync-cli from 1.0.43 to 1.0.52

**Problem.** `livesync-cli` had been pinned to 1.0.43 since 2026-11-03. 1.0.44 refused to start its daemon on state written by older versions ("[Legacy state] ... owner is unknown"). The only way past that is `fetch --force`, and in 1.0.44 that failed at random.

**Checked first.**

- The release notes for 1.0.47 list "Fixed repeated CouchDB Fetch failures in an existing Vault" (#1329).
- The 1.0.44 truncation fix applies only to S3 remotes, and this setup uses CouchDB.
- The NFC path-identity change in 1.0.45 leaves existing settings on Legacy.
- Arcane found no OS packages to patch in 1.0.52-cli, and it has 0 fixable criticals. It runs the upstream image, so the `-patched` tag and `pull_policy: never` are gone.

**Changed.**

- Stopped the daemon. Archived `cli-db/` and `vault/` to `/mnt/storage/backups/livesync-pre-1.0.52-*`, with a SHA-256 list of every vault file.
- Switched the image to `ghcr.io/vrtmrz/livesync-cli:1.0.52-cli` ([compose](compose/obsidian-livesync/docker-compose.yml)).
- 1.0.52 refused to start with the expected legacy-state error. A one-off `fetch --force` rebuilt the local database from CouchDB, which holds the authoritative copy: 1330 files processed, 761 completed, 569 skipped, 0 failed.

**Verified.**

- After the fetch, all 764 vault files match their pre-upgrade checksums.
- The daemon reached "LiveSync active" with 0 restarts.
- A test note created in `vault/` was uploaded about a minute later (`_bulk_docs` 201), and its deletion also reached CouchDB.
- Right after the fetch the daemon spent a few minutes writing checkpoints, then settled to about one a minute, the same as 1.0.43.

**Follow-up.** Deleted the `1.0.43-cli-patched` image. A rollback means pulling `1.0.43-cli` again and restoring the backups.

## 2026-11-25

### Kept n8n on 2.49.6, and the update check now skips pre-releases

**Problem.** The weekly update check reported n8n 2.49.6 → 3.4.0. Every n8n 3.x release is marked pre-release on GitHub, n8n's v3.0 breaking-changes page calls 3.0 "an early access release", and n8n's `latest` and `stable` Docker tags still point to 2.49.6. Docker Hub tags don't mark pre-releases, so the check counted 3.4.0 as an update.

**Reviewed before deciding.**

- The two Rocketbook workflows use no node removed in 3.0 (Cron, Interval, Read/Write Binary File, Function, Item Lists and the others).
- Their Code nodes use neither `$evaluateExpression` nor environment access.
- All node IDs are under the new 64-character limit, and there is no `binaryData` folder for the 3.0 storage rename.
- The 3.0 database migration is one-way, and no downgrade is documented.

**Decision.** Stay on 2.49.6, the current stable release, until 3.x reaches n8n's stable channel.

**Changed.** In [`scripts/image-update-check.py`](scripts/image-update-check.py):

- New `STABLE_RELEASES` setting: for repositories listed there, a newer tag is reported only if GitHub lists it as a published, non-pre-release release. It currently lists `n8nio/n8n` → `n8n-io/n8n`, with tags `n8n@X`.
- Timeouts and dropped connections are now retried, the same as 429s. A dry run had hit one Docker Hub timeout on slskd.

The installed script was backed up first.

**Verified.** A dry run finishes with no errors. It no longer reports n8n, and it still reports `livesync-cli` 1.0.43 → 1.0.52 (held back on purpose).

### Fixed the weekly image update check for patched images

**Problem.** `image-update-check` (Mondays 09:00) treated `-patched` as part of the version. No registry has tags ending in `-patched`, so after today's switch it silently stopped reporting new releases for every patched service. `livesync-cli`'s `1.0.43-cli-patched` didn't even match its version pattern. Arcane's own image-update notification can't fill the gap, because it treats local tags as uncheckable. A dry run also hit HTTP 429 from ghcr.io on the Immich tag lists.

**Changed.** In [`scripts/image-update-check.py`](scripts/image-update-check.py):

- Strips a `PATCH_SUFFIX` (default `-patched`) before comparing, so patched images are checked against their upstream release. Those lines in the report say to re-patch in Arcane after updating.
- Retries tag listings on HTTP 429, honouring `Retry-After` (up to 4 attempts, at most 120 s wait).

The installed script was backed up first.

**Verified.**

- The check now covers all 12 version-pinned containers. 11 of them run patched images.
- A dry run reports `livesync-cli` 1.0.43 → 1.0.52 (held back on purpose, see its compose comment) and `n8n` 2.49.6 → 3.4.0 (a major version). Immich's tag lists loaded on retry.
- `it-tools` is still skipped, as before: its tag `2024.10.22-7ca5933` is not a plain version.

**Still open.** Immich's Postgres and valkey are pinned by digest, which this check doesn't follow. Their updates arrive with Immich releases, so check upstream's compose file when updating Immich.

### Turned on Arcane's image update notifications

**Changed.** Turned on the `image_update` event on Arcane's Discord provider. Only `container_update` is still off. The webhook token was re-read from `/etc/discord-notify.env`. The v3.1.1 source (`internal/imageupdate/service.go`) marks each update as notified after delivery, so the hourly poll announces a given update only once.

**Limitation.** Arcane's update check (`image_updates`) marks every `-patched` tag as `local`, because those tags exist only on this host, and never checks them. Arcane also checks the other images only for a new digest of the same tag, not for newer version tags. In practice the notification covers:

- rebuilt `latest` images for Nextcloud AIO, which AIO updates itself
- digest rebuilds of n8n, Arcane and the pinned tags

New releases of the patched services (Home Assistant, Immich, NPM, Vaultwarden and the others) won't trigger it.

**Verified.**

- Arcane's notification settings show `image_update`, `prune_report`, `auto_heal` and `vulnerability_found` enabled.
- Arcane reported "Test notification sent successfully" for a test image-update notification.

### Turned on Arcane's prune report notifications

**Changed.** Turned on the `prune_report` event on Arcane's Discord provider, alongside `vulnerability_found` and `auto_heal`. The webhook token was re-read from `/etc/discord-notify.env` again. The v3.1.1 source (`internal/notification/service.go`, `SendPruneReportNotification`) shows a report is posted only when the 04:00 prune reclaims space, removes something, or hits an error. Runs with nothing to prune send nothing.

**Verified.**

- Arcane's notification settings show `prune_report`, `auto_heal` and `vulnerability_found` enabled.
- Arcane reported "Test notification sent successfully" for a test prune-report notification.

### Turned on Arcane's auto-heal notifications

**Changed.** Turned on the `auto_heal` event on Arcane's Discord provider, so every container restart made by auto-heal now posts to Discord. The `vulnerability_found` event stays on, and the other events stay off. The webhook token was re-read from `/etc/discord-notify.env`, because Arcane's API returns it blank.

**Verified.**

- Arcane's notification settings show `auto_heal` and `vulnerability_found` enabled.
- Arcane reported "Test notification sent successfully" for a test auto-heal notification.

### Sent Arcane's vulnerability notifications to Discord

**Problem.** Arcane's threat intelligence (the CISA KEV catalog and FIRST EPSS scores) was already on, but Arcane had no notification provider, so nothing it found reached anyone.

**Changed.**

- Added a Discord notification provider in Arcane that uses the same webhook as the host's other alerts. The webhook ID and token were read from `/etc/discord-notify.env` and sent straight to Arcane's API. Arcane stores them in its own database, not in this repository.
- Only the `vulnerability_found` event is enabled. The image update, container update, prune report and auto-heal events are off.
- Checked in Arcane's v3.1.1 source what the event sends (`internal/vulnerability/children/scan/service.go`, `NotifySummary`). It is one daily summary after the midnight scan, counting fixable vulnerabilities by severity with up to five example CVEs. It is not one message per CVE, and nothing is sent when there are no fixable findings.
- Arcane has no notification specifically for KEV or EPSS. "Known exploited in a running image" appears only on its dashboard.

**Verified.** Sent a test of the vulnerability notification through `POST /notifications/settings/discord?action=test`. Arcane reported "Test notification sent successfully", and the Discord request returned 200.

### Turned on Arcane's vulnerability update gate

**Changed.** Turned on `vulnerabilityUpdateGateEnabled` with the default limits: at most 0 critical findings, and no limit on high, medium or low. Arcane now runs Trivy on the new image before any update made through Arcane (its update action or auto-update, which is off) and blocks the update if the image goes over the limit. `trivyIgnoreUnfixed` is on, so only criticals that already have a fix count. Updates done from the shell with `docker compose` don't go through the gate.

**Trade-off, chosen deliberately.** Until upstream fixes the remaining library criticals, Arcane will block updates for Home Assistant (`Authlib`) and immich-machine-learning (`anyio`, `certifi`), even for a release that improves on the running one. Those updates go through the shell, with a manual Trivy scan as before.

**Verified.** Arcane's settings show the gate enabled with `vulnerabilityUpdateGateMaxCritical` set to 0.

### Added healthchecks to the containers that had none

**Problem.** Seven containers had no healthcheck. Arcane's auto-heal and `homelab-health-check` couldn't tell whether they were working, only whether they were running.

**Changed.** Added a Docker healthcheck to six of them (30 s interval, 10 s timeout, 3 retries). Each probe uses a tool already in its image:

| Container | Probe | Start period |
|---|---|---|
| NPM | `GET :81/api/` returns `"status":"OK"` | 30 s |
| Home Assistant | `GET :8123/manifest.json` (host network) | 120 s |
| n8n | `GET :5678/healthz` | 60 s |
| Navidrome | `GET :4533/ping` | 30 s |
| CouchDB | `GET :5984/_up`, authenticated with the container's own `COUCHDB_USER`/`COUCHDB_PASSWORD` (`require_valid_user` is on, so it can't be probed anonymously) | 30 s |
| it-tools | `GET :80/` | 15 s |

Left without a healthcheck:

- **livesync-cli** has no HTTP endpoint. Its state folder doesn't change while it is idle, so the only thing a probe could test is whether CouchDB is reachable, and CouchDB now has its own check. Its restart policy covers crashes.
- **Arcane** is distroless (no shell), and auto-heal skips it anyway.

**Verified.**

- All six report `healthy` after recreation. Each probe was run by hand inside its container first, and the anonymous CouchDB probe failed as expected.
- livesync-cli resumed its `_changes` feed against CouchDB straight after the restart.
- Every NPM proxy host still answers, with the same codes as before.

### Turned on Arcane's auto-heal

**Changed.** Set `autoHealEnabled` to `true`, keeping Arcane's defaults: a check every 5 minutes, at most 5 restarts per container in a 30-minute window, and no excluded containers. It restarts running containers whose healthcheck reports `unhealthy`, so it applies only to the 14 containers with healthchecks: the Immich stack, Nextcloud AIO, Vaultwarden, slskd and SnapOtter. Arcane never restarts its own container.

`homelab-health-check` only sends alerts and never restarts anything, so the two don't overlap. A container that auto-heal brings back is cleared by the next health check. One that stays unhealthy past the restart limit still raises a Discord alert.

**Verified.** The first run at 23:20 completed and logged that it skips Arcane's own container. Nothing was unhealthy, so nothing was restarted.

### Turned on Arcane's scheduled prune

**Changed.** Turned on `scheduledPruneEnabled` and moved `scheduledPruneInterval` from midnight to `0 4 * * *`, so the prune doesn't overlap the midnight vulnerability scan. The prune modes stay at Arcane's defaults:

- stopped containers
- dangling images only, so tagged images, including every `-patched` tag, are kept
- unused networks
- volumes: never
- build cache: never

**Verified.** A dry check found nothing to prune right now: no stopped containers, no dangling images and no unused networks. Arcane's job list shows "scheduled-prune" enabled, with its next run at 04:00.

**Note.** Anything left stopped on purpose will be deleted at 04:00, though its volumes and bind-mounted data are kept. AIO recreates its helper containers, such as watchtower, when it needs them.

### Turned on Arcane's scheduled vulnerability scan

**Changed.** Set `vulnerabilityScanEnabled` to `true` through Arcane's API. It was `false`, which is why the scan results went stale today. The schedule is unchanged at `0 0 * * *`, so Trivy scans every image nightly at midnight. Auto-patching (`imageAutoPatchEnabled`) stays off: patched images still have to be scanned and switched in each compose file by hand.

**Verified.** Arcane's job list shows the "Vulnerability Scan" job enabled, with its next run at 00:00.

### Patched the remaining images through Arcane's API and moved Immich Postgres to Arcane's patch

**Problem.** Arcane's first patch run left Vaultwarden, SnapOtter, n8n and it-tools unpatched. It never attempted Immich's valkey, because that image is referenced only by digest. Immich Postgres was on the local Dockerfile build from earlier today. Arcane's vulnerability results were also stale.

**Changed.**

- Connected to Arcane's API with a scoped API key and ran the patches one at a time. The earlier "lease does not exist" failures came from patches running in parallel.
- New patches:
  - `vaultwarden/server:1.37.5-patched` ([compose](compose/vaultwarden/docker-compose.yml)). The data directory and a `/vaultwarden backup` copy were archived to `/mnt/storage/backups/` first.
  - `snapotter/snapotter:2.3.0-patched` and `corentinth/it-tools:2024.10.22-7ca5933-patched` ([compose](compose/utilities/docker-compose.yml)).
  - `valkey/valkey:9-patched`, given an explicit tag because the source image has no tag.
  - `ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0-patched` ([compose](compose/immich/docker-compose.yml)), in report mode, so only packages with known CVEs were updated. PostgreSQL 14.19, vchord 0.4.3 and pgvector 0.8.1 are unchanged. A checked `pg_dumpall` is in `/mnt/storage/backups/`. This replaces the local `postgres-patched` Dockerfile build, which has been removed.
- n8n can't be patched. The image is built on Docker Hardened Images, its apk repository (`dhi.io`) needs authentication, and it ships no `apk`. It has 0 criticals.
- Had Arcane rescan every image in use, which refreshed its dashboard.

**Effect (Trivy, critical / unique high CVEs):**

| Image | Original | Patched |
|---|---|---|
| vaultwarden 1.37.5 | 4 / 174 | 0 / 56 |
| it-tools | 3 / 37 | 0 / 0 |
| snapotter 2.3.0 | 0 / 2 | 0 / 0 |
| valkey 9 | 0 / 57 | 0 / 50 |
| immich postgres | 23 / 120 | 7 / 93 (the local build was 7 / 104) |

**Verified.**

- All recreated containers are running, and the ones with healthchecks report healthy.
- Vaultwarden's `/api/alive` responds and it logs no errors.
- Immich: both extensions load, similarity queries use `clip_index`, all 5011 assets are present, and `/api/server/ping` returns 200. immich-server logged Redis errors only while valkey restarted, and valkey reports 83 connected clients.
- `tools`, `it` and `vault` return 200 through NPM.
- Arcane's rescan shows criticals only in Home Assistant (1), immich-machine-learning (2) and Immich Postgres (4, all Go stdlib in `gosu`). Every one is in an application library or an upstream binary that Copa can't patch.

**Still open.** On every version bump, re-patch as described in the entry below.

**Follow-up.** Deleted the unpatched original images (Vaultwarden, SnapOtter, it-tools, valkey, Immich Postgres). The other originals were already gone. Rolling back or re-patching an image now means pulling its original again first.

### Switched eight containers to Arcane's patched images

**Problem.** Arcane's image patching ran Copacetic on every image at about 22:23. It writes a `<tag>-patched` image with the OS packages updated. Nothing used these images yet.

**Changed.**

- Scanned each patched image against its original with Trivy (critical and high) before using it.
- Switched these services to the `-patched` tag, with `pull_policy: never` because the tags exist only on this host:
  - Navidrome and slskd ([compose](compose/music/docker-compose.yml))
  - NPM ([compose](compose/homelab-core/docker-compose.yml))
  - immich-server and immich-machine-learning ([compose](compose/immich/docker-compose.yml))
  - Home Assistant ([compose](compose/homeassistant/docker-compose.yml))
  - CouchDB and livesync-cli ([compose](compose/obsidian-livesync/docker-compose.yml))
- `immich_postgres` keeps the Dockerfile build from the entry below, because Arcane made no patch for it. Removed `pull_policy: build` from that service, since it rebuilt the image and restarted the database on every `up`.
- Nextcloud AIO was not switched. The mastercontainer recreates its containers from upstream tags, and those images already had 0 criticals. Arcane's five unused AIO `-patched` images were deleted afterwards.
- Did not use the failed patches: n8n (`apk update` failed), Vaultwarden and SnapOtter (image load error), and it-tools (Copa version conflict).

**Effect (critical / high):**

| Image | Original | Patched |
|---|---|---|
| home-assistant 2026.11.3 | 5 / 62 | 2 / 35 |
| immich-server v3.4.2 | 3 / 217 | 1 / 109 |
| immich-machine-learning v3.4.2 | 2 / 71 | 2 / 67 |
| nginx-proxy-manager 2.17.1 | 1 / 222 | 1 / 146 |
| livesync-cli 1.0.43 | 1 / 50 | 1 / 48 |
| couchdb 3.5.3 | 0 / 150 | 0 / 75 |
| navidrome 0.64.2 | 0 / 30 | 0 / 6 |
| slskd 0.26.2 | 0 / 2 | 0 / 0 |

The criticals that remain are in application libraries (`Authlib`, `python-jose`, `anyio`, `certifi`) or have no fixed package (libxml2, minizip, NPM's `openssh-client`). Copa only updates OS packages.

**Verified.**

- All recreated containers are running, and the ones with healthchecks report healthy.
- The logs show no new errors. Home Assistant's Bluetooth-permission error was already in the previous log.
- `nginx -t` passes, and every NPM proxy host answers: 200, a 302 to login, or CouchDB's 401.

**Still open.** Patched tags don't track upstream. On each version bump, update the base tag, re-run Arcane's patch, and then switch to the new `-patched` tag. If it can't be patched, drop the suffix and `pull_policy` instead.

### Removed the stale Corvid dev Postgres container

**Changed.** Removed the `corvid-postgres-1` container, which had been stopped since 2026-11-03 and whose project folder no longer exists. Also removed its `postgres:18.6-alpine` image, which had 2 criticals (Brotli, Go stdlib). Also removed its `corvid_pgdata` volume, at the user's request.

**Verified.** The container, the image and the volume are no longer listed.

### Rescanned every image for criticals, patched Immich's Postgres image and removed superseded images

**Problem.** Arcane's 17:00 scan results were stale: the old n8n 2.36.7, Immich v3.1.0 and valkey images were still on disk after today's updates and still counted. A fresh Trivy scan (critical only) of every running image found the most criticals in `immich_postgres` (23). Immich v3.4.2 still pins the 13-month-old `ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0` digest, and no rebuilt tag exists. The `-pgvector0.8.1` variant has the same Debian base and the same 23 findings.

**Changed.**

- Removed the unused images `immich-server:v3.1.0`, `immich-machine-learning:v3.1.0`, `n8n:2.36.7` and the old valkey digest (2.8 GB).
- Added [`compose/immich/postgres-patched/Dockerfile`](compose/immich/postgres-patched/Dockerfile). It builds `FROM` the exact upstream digest and runs `apt-get install --only-upgrade` for Perl, OpenSSL and GnuTLS only. PostgreSQL 14.19, vchord 0.4.3 and pgvector 0.8.1 are byte-for-byte unchanged. The compose file builds it as `local/immich-postgres:…-patched`.
- A `pg_dumpall` is in `/mnt/storage/backups/`, taken right after the switch. The pre-switch dump failed on a permissions error, and the container was recreated anyway. The data directory is a bind mount and was not touched.

**Verified.**

- Trivy finds 7 criticals in the patched Postgres image (was 23).
- `immich_postgres` is healthy, the `vchord` and `vector` extensions load, and an ordered similarity query uses `clip_index`.
- All four Immich containers are healthy, and `/api/server/ping` returns 200 through NPM.

**Remaining criticals, none with a fix available on this host:**

| Image | Findings | Why it stays |
|---|---|---|
| immich-postgres (patched) | 4 Go stdlib in `gosu`, plus zlib (minizip), SQLite, libxml2 | `gosu` is upstream's binary. The other three have no Debian fix yet. |
| immich-server v3.4.2 | OpenEXR ×2, libxml2 | Already the latest release, so this waits on upstream. |
| immich-machine-learning v3.4.2 | `anyio`, `certifi` | Same as immich-server. |
| home-assistant 2026.11.3 | OpenSSH (client only), `Authlib`, `python-jose` | Same as immich-server. |
| vaultwarden 1.37.5 | MariaDB ×2 | Server-side bugs. The image only has the client library, and Vaultwarden uses SQLite. |
| it-tools | libxml2, OpenSSL | Upstream has not released since 2024. |
| nginx-proxy-manager 2.17.1 | `openssh-client` | Client only, with no fix. Already the latest release. |
| livesync-cli 1.0.43 | zlib (minizip) | No fix. |

**Still open.** Revert the Postgres build once Immich pins a rebuilt image. Arcane needs a manual rescan to drop its stale results, because its scheduled scan is disabled.

### Added an external heartbeat so a down host raises an alert

**Problem.** All alerts were sent by the host itself (unit failures, the 5-minute health check, smartd). If the host was powered off, crashed, hung, or lost its internet connection, nothing was posted, and the silence looked the same as everything being fine.

**Changed.** Added `heartbeat.service` and `heartbeat.timer` ([units](system/)), with the ping URL in `/etc/heartbeat.env` (root, mode 600; [example](system/heartbeat.env.example)). Every 2 minutes, starting 1 minute after boot, the service pings a Healthchecks.io check (`curl -fsS -m 10 --retry 5`). The check has a 5-minute period and a 5-minute grace time, and Healthchecks.io posts to Discord when pings stop and again when they resume. The heartbeat runs separately from the health check, so a failing health check is not reported as the host being down.

**Verified.** Stopped `heartbeat.timer` after the 19:25 ping. Healthchecks.io marked the check down at 19:35, which is the period plus the grace time, and the alert arrived in Discord. A manual "Ping now" from the dashboard at 19:36 brought the check back up, and the recovery message also arrived in Discord. A scheduled transient timer restarted `heartbeat.timer` at 19:44, and the host's pings succeeded again from 19:44.

**Still open.** Nothing.

### Router: made remote access work through the router's Tailscale

**Problem.** Tailscale was turned on on the router at 18:29 from the GL interface, with "Remote access to LAN" and exit node. The router then also advertised the LAN subnet, and Tailscale made it the primary subnet router in place of the host. From then on remote clients failed in two ways:

- The router forwarded their traffic to the LAN without rewriting the source address. The host answered the tailnet addresses through its own Tailscale interface, so connections never completed.
- dnsmasq ignored their split-DNS queries ("ignoring query from non-local network"). Its `local-service` option only accepts subnets of its own interfaces, and the router's tailnet address is a /32.

LAN clients were not affected.

**Changed.** On the router, with the old `firewall` and `dhcp` configs copied to `/root/bak-2026-11-25/`:

- Added a fw3 NAT rule, `Tailnet-to-LAN-masquerade`: source `100.64.0.0/10`, outgoing zone `lan`, target `MASQUERADE`. GL's own "masquerade" Tailscale option only applies to traffic leaving into the tailnet. Tailscale's own SNAT chain exists but never matches, because GL runs `tailscaled` with netfilter mode `nodivert`.
- `dhcp.@dnsmasq[0].localservice=0`. The WAN zone drops all input and has no DNS rule, so DNS is still unreachable from outside.

**Verified.** The router logged no new "non-local network" warnings after the change. Conntrack shows the remote client's DNS queries answered and its HTTPS connections to the host established, with replies addressed to the router. NPM logs requests arriving from the router's address.

**Still open.** Enabling Tailscale on the router also changed dnsmasq's local domain from `lan` to the tailnet's MagicDNS suffix. GL's script stores the old value in `tailscale.settings.original_domain`.

### Added a hook that restarts containers left with a stale Docker socket

**Problem.** `live-restore` keeps containers running while dockerd restarts. But when `docker.socket` restarts, as it did during today's 16:37 Docker package upgrade, `/var/run/docker.sock` is recreated. Containers that bind-mount it keep the deleted socket. The Nextcloud AIO mastercontainer lost all Docker access this way (see the AIO entry below), and so would Arcane.

**Changed.** Added `/usr/local/bin/docker-sock-refresh.sh` and `docker-sock-refresh.service`. The service is a oneshot that is `WantedBy=` and `BindsTo=docker.service`, so it runs on every Docker start, with `OnFailure=notify-failure@%n.service`.

The script:

1. Waits for dockerd to answer.
2. Finds running containers that mount `/var/run/docker.sock`.
3. Compares the socket inode each one sees through `/proc/<pid>/root` with the host's.
4. Restarts only the containers that don't match, then checks them again.

**Verified.**

- First start, with nothing stale: both containers reported "socket current" and nothing was restarted.
- `systemctl restart docker`: the hook ran again. The socket is held by `docker.socket`, so it was not recreated, and nothing was restarted.
- `systemctl stop docker.service docker.socket`, then starting both again: the socket inode changed from 8138 to 23089. The hook found both the mastercontainer and Arcane stale, restarted them, and confirmed both current. The mastercontainer can list containers, and Arcane returns 200 through NPM.
- No container is unhealthy afterwards.

### Updated Nextcloud AIO, which also moved Nextcloud from 34 to 35

**Problem.** Arcane's Trivy scan found critical CVEs (Brotli, Perl) in the AIO apache, nextcloud, imaginary, postgresql and mastercontainer images, and rebuilt images were available. AIO's own update path was also broken without anyone noticing. The mastercontainer had started at 16:01, Docker restarted at 16:37, and its bind-mounted `/var/run/docker.sock` still pointed at the old, deleted socket. Every Docker call from AIO failed, including its own scheduled updates.

**Changed.**

- Took a `pg_dump` of the Nextcloud database and a tarball of `/mnt/storage/nextcloud` into `/mnt/storage/backups/` first. AIO's own borg backup is not configured on this host.
- Restarted `nextcloud-aio-mastercontainer` so it mounts the live socket again.
- Ran `/daily-backup.sh` with `AUTOMATIC_UPDATES=1 START_CONTAINERS=1` twice: the first run updates the mastercontainer, and the second pulls and recreates the other containers.
- The new images upgraded Nextcloud from 34.0.4 to 35.0.3 (a major version).
- The third-party app `files_external_gdrive_v2` 2.1.0 is not compatible with Nextcloud 35 and stays disabled. No external storage mounts were configured, so nothing used it.

**Verified.**

- All six AIO service containers are healthy.
- `occ status` reports 35.0.3.2, with no maintenance mode and no pending database upgrade.
- The other third-party apps (calendar, contacts, deck, notes, tasks, guests, twofactor_webauthn, user_migration) are enabled at updated versions.
- `status.php` returns 200 through NPM.
- Trivy finds 0 critical vulnerabilities in all seven AIO images.

**Still open.** If Docker restarts again, the mastercontainer loses socket access again until it is restarted. *Fixed later the same day by `docker-sock-refresh.service`; see the entry above.*

### Updated n8n and Immich to clear critical image vulnerabilities

**Problem.** Arcane's Trivy scan of every image on the host reported critical vulnerabilities in 13 images. The two worst were both pinned well behind upstream:

- `n8nio/n8n:2.36.7`: 40 critical, including 21 sandbox-escape and code-execution CVEs in the bundled `vm2` 3.11.6, plus `shell-quote`, `simple-git`, `handlebars` and the image's OpenSSH packages.
- `immich-server:v3.1.0` (28 critical) and `immich-machine-learning:v3.1.0` (13 critical): Pillow heap overflows in the ML image, `proxy-addr` IP spoofing, `handlebars`, Mesa, Brotli and Perl in the server image. Immich v3.4.0's release notes also list security fixes in Immich itself.

**Changed.**

- n8n: `2.36.7` → `2.49.6` (current stable). No breaking changes are listed inside 2.x. `/mnt/storage/n8n` was archived to `/mnt/storage/backups/` first. Database migrations ran on startup.
- Immich: `IMMICH_VERSION` `v3.1.0` → `v3.4.2`. The `pg_dumpall` taken beforehand is in `/mnt/storage/backups/`. The valkey digest and healthcheck were updated to match upstream's v3.4.2 compose file. The Postgres image is unchanged upstream. The opt-in `MACHINE_LEARNING_MODEL_REVISION=v2` was not enabled.
- Each new image was scanned with Trivy before it was deployed.

**Verified.**

- Trivy, critical only: n8n 2.49.6 has 0 (was 40). immich-server v3.4.2 has 3 (was 28): OpenEXR and libxml2, with no fixed Debian package yet for libxml2. immich-machine-learning v3.4.2 has 2 (was 13): `anyio` and `certifi`.
- n8n `/healthz` returns ok, `n8n --version` reports 2.49.6, and the workflow index loaded its published workflow.
- All four Immich containers are healthy, migrations finished, and `/api/server/version` reports 3.4.2.
- Both services return 200 through NPM.

**Not acted on, reviewed as not reachable.** Vaultwarden's two MariaDB criticals are server-side bugs, but the image only ships the client library and Vaultwarden runs on SQLite. Home Assistant's OpenSSH critical is a server password-auth bug, but the image only has the client. Both images are already on the latest release.

**Still open.**

- The Nextcloud AIO containers have rebuilt images waiting (Brotli and Perl fixes). *Done later the same day; see the entry above.*
- Home Assistant's bundled `Authlib` has a critical CVE, and no Home Assistant release fixes it yet.
- The residual Immich criticals listed above wait on upstream.

### Router: switched upstream DNS to DNS-over-HTTPS

**Problem.** dnsmasq on the router sent every LAN lookup it couldn't answer from cache to 1.1.1.1 and 8.8.8.8 in plain text over port 53. The ISP and anything else on the path could read or alter them.

**Changed.** On the router, through GL's own DNS API (`gl-session` module `dns`, `set_config`), so the GL interface shows the same setting:

- Mode `secure`, protocol DoH, provider Cloudflare, server "Standard" (unfiltered): `https://cloudflare-dns.com/dns-query`.
- GL starts `dnsproxy` on port 5453. dnsmasq now has `no-resolv` and `server=127.0.0.1#5453`, so it keeps answering clients, caching and applying the local overrides, but forwards upstream only through `dnsproxy`.
- `dnsproxy` uses plain DNS to 8.8.8.8 and 1.1.1.1 only to look up the address of `cloudflare-dns.com` itself.
- Rebind protection stays on.
- The previous `gl-dns-v2`, `dhcp` and `network` configs were copied to `/root/bak-2026-11-25/` on the router.

**Verified.**

- Public names resolve from the router and from the host, and nonexistent names return no answer.
- The service domain and its subdomains still resolve to the host's LAN address.
- The rebind test name still gets no answer.
- Connection tracking on the router shows its upstream DNS traffic on port 443 only, with no plain port 53 queries leaving the router or the LAN.
- Uncached lookups take 26 to 37 ms and cached ones 0 to 1 ms.

**Still open.** Clients that hard-code their own resolver (for example 8.8.8.8) still send plain DNS directly. GL's "force DNS" option would redirect them, and is left off.

### Router: redirected the admin interfaces to HTTPS

**Problem.** Both of the router's admin interfaces answered on plain HTTP on the LAN: the GL interface (nginx, port 80) and LuCI (uhttpd, port 8080). Logging in over those ports sent the admin password and session in the clear.

**Changed.** On the router, both interfaces now use their built-in redirect option:

- GL interface: `oui-httpd.main.redirect_https=1`, and nginx restarted.
- LuCI: `uhttpd.main.redirect_https=1`, and uhttpd restarted.

Both still use the router's self-signed certificate.

**Verified.**

- `http://<router>/` returns 302 to `https://<router>/`.
- `http://<router>:8080/cgi-bin/luci` returns 307 to port 8443.
- The GL interface loads over HTTPS, and its `/rpc` API answers.
- LuCI's login page loads over HTTPS.

### Router: turned on DNS rebind protection

**Problem.** dnsmasq on the router had `rebind_protection='0'`. It passed on upstream answers that put a public name on a private or loopback address. A malicious web page can use that kind of answer (a DNS rebinding attack) to reach devices on the LAN from a browser.

**Changed.** On the router, `dhcp.@dnsmasq[0].rebind_protection=1`, and dnsmasq restarted. dnsmasq's generated config now has `stop-dns-rebind`. `rebind-localhost-ok` was already set. No `rebind_domain` exceptions were needed, because the router answers the service domain itself with an `address=` override, and rebind protection doesn't apply to its own answers.

**Verified.** A test name that resolves publicly to a private address (`192.168.1.1.nip.io`) now gets no answer. dnsmasq logs that rebind protection is active. The service domain and its subdomains still resolve to the host's LAN address from the router and from the host. `console.gl-inet.com` still points to the router, and public names resolve normally.

### Router: disabled unused GL services

**Problem.** The router was running GL services for hardware it doesn't have or features that are off: cellular modem and SMS managers (the Flint 2 has no modem), deep packet inspection, and `udpspeeder`, which listened on UDP 4095 and 4096 on every interface for a multipath tunnel that is turned off (`mptun.enable=0`).

**Changed.** On the router, each of these was stopped and disabled at boot with `/etc/init.d/<name> stop` and `disable`: `gl_cellular_manager`, `sms_manager`, `smstools3`, `modem_signal`, `udpspeeder`, `gl_dpi` and `gl_dpi_flow_statistics`.

Left alone on purpose:

- `carrier-monitor` watches the Ethernet link state, so it isn't cellular-related.
- The `mptun`, `mpifd` and `mpflow` services aren't running anyway.
- A firmware-owned cron job runs an ARP scan once a minute.

**Verified.** None of the disabled processes are running, and UDP 4095 and 4096 are closed. The router still resolves names and reaches the internet, the host reaches the internet, and the admin interface loads.

**Trade-off.** With DPI off, the GL interface no longer shows per-app traffic statistics for clients, and parental controls (already off) would not work. Turn it back on with `/etc/init.d/gl_dpi enable && /etc/init.d/gl_dpi start`, and the same for `gl_dpi_flow_statistics`.

### Router: turned off its Wi-Fi radios and repeater mode

**Problem.** Wi-Fi in the house comes from the UniFi access points. Every SSID on the router was already disabled, but both radios were still enabled, and repeater auto-connect (`repeater.auto=1`) kept the client interfaces `apcli0` and `apclix0` around for scanning.

**Changed.** On the router: `wireless.mt798611.disabled=1` (2.4 GHz) and `wireless.mt798612.disabled=1` (5 GHz), then `wifi reload`. `repeater.@main[0].auto=0`. The `gl-repeater` daemon is left installed and running, idle, so the GL admin interface keeps working.

**Verified.** None of the radio interfaces (`ra*`, `rax*`, `apcli*`) are up, and none have passed any traffic. Wired networking and internet access from the host still work.

### Router: shaped uploads with SQM to fix bufferbloat

**Problem.** Uploads made the whole connection lag. With 4 upload streams running, ping from the host to 1.1.1.1 had a median of 584 ms and a p90 of 759 ms, against 27 ms idle. The uplink measured about 7 Mb/s.

**Changed.** On the router, SQM (CAKE, `piece_of_cake.qos`) is turned on for the WAN interface `eth1`, shaping upload only: `upload=6000` kbit/s, `download=0`. The `sqm` section had pointed at `br-lan` with placeholder rates of 10 Gb/s. Downloads are not shaped, and hardware NAT is left on.

**Verified.** The same upload test now gives a median of 41 ms and a p90 of 90 ms, with about 5.1 Mb/s of upload throughput. `tc -s qdisc` shows CAKE on `eth1` handling the traffic and dropping packets. Downloads are unaffected: about 305 Mb/s, against 322 Mb/s before, which is within run-to-run noise.

**Still open.** The 6 Mb/s cap is fixed while 5G uplink capacity varies. On a weaker-signal day latency can creep back, and on a better day some upload speed goes unused. Download latency under load is still about +100 ms. Shaping downloads too would mean a fixed cap of a few hundred Mb/s that the router's CPU would have to handle.

### Router: stopped DNS query logging and removed a stale IPv6 port rule

**Problem.** A read-only review of the GL.iNet Flint 2 found two things worth fixing:

- dnsmasq had `logqueries` on. Query lines made up 3,973 of the 4,163 lines in the router's 512 KB log ring, so the log only reached back about 15 minutes. A WAN reconnect two hours earlier had already been pushed out, so dropouts could not be diagnosed. It also recorded every DNS lookup on the LAN.
- A custom firewall rule, `Allow-Nath-Serv-HTTPS-v6`, let the internet reach port 443 on the host's global IPv6 address. The ISP has since handed out a new prefix, so the rule matched nothing. It was dead, but if someone updated the address it would expose the reverse proxy over IPv6, which the public DNS no longer advertises (finding 7).

**Changed.** On the router, with a `sysupgrade -b` config backup taken first and kept on the host:

- `dhcp.@dnsmasq[0].logqueries` set to `0`, and dnsmasq restarted.
- The `Allow-Nath-Serv-HTTPS-v6` rule deleted, and the firewall reloaded.

**Verified.** dnsmasq's generated config no longer has `log-queries`, and the log now shows only service messages. `ip6tables` has no rule for port 443. The router still answers the local override for the service domain with the host's LAN address, and the host resolves names and reaches the internet. The review also confirmed the router has a static DHCP lease for the host (finding 16).

**Still open.**

- The router's link to the switch runs at 1 Gb/s on a router port that supports 2.5 Gb/s, because the switch end is a 1.25 Gb/s SFP module. It is not a bottleneck: internet throughput is about 320 Mb/s, and LAN-to-LAN traffic stays inside the switch.
- Bufferbloat: latency from the host rose from about 27 ms idle to about 120 ms under a download and about 580 ms under an upload (upload measured at about 7 Mb/s). SQM is configured on the router but off. Turning it on is a trade-off against hardware NAT and throughput, so it has not been changed.

### Added n8n to the nightly backup (finding 2, partly)

**Problem.** n8n was the last service whose state was not backed up. That includes the "Rocketbook → Obsidian" workflow, two saved credentials, and the key that encrypts them.

**Changed.** [`homelab-backup.sh`](scripts/homelab-backup.sh) has a new `n8n` step:

- `/mnt/storage/n8n` is copied with `rsync`, without event logs or `crash.journal`.
- `database.sqlite` is copied with SQLite's online backup API.
- `config` is included, because the saved credentials cannot be decrypted without the key in it.

The Rocketbook inbox that n8n writes to is in the Obsidian vault, which was already backed up. The previous script is kept on the server as `homelab-backup.sh.bak-2026-11-25-n8n`.

**Verified.** A manual run reported every step ok. The snapshot contains `n8n/config` and `n8n/database.sqlite`. The database, restored to a scratch directory, passed `PRAGMA integrity_check` and lists both workflows ("Rocketbook → Obsidian" active, the test copy inactive) and 2 credentials.

### Added NPM and Arcane to the nightly backup (finding 2, partly)

**Problem.** The NPM volumes hold every proxy host, the access lists, the wildcard certificate and the DuckDNS settings. Arcane's volume holds its users and settings. None of them were backed up, so losing the NVMe meant rebuilding all 13 proxy hosts by hand.

**Changed.** [`homelab-backup.sh`](scripts/homelab-backup.sh) has two new steps:

- `nginx proxy manager`: copies `npm_data` without logs, and `npm_letsencrypt`, with `rsync`. `database.sqlite` is copied with SQLite's online backup API.
- `arcane`: copies `arcane_data` without the databases and the stale `initial-admin-password`. `arcane.db` and `arcane.francis.db` get SQLite backup copies. It also copies `arcane.env`, whose encryption key is needed to read Arcane's stored secrets after a restore.

The staging directory is root-only and the restic repository is encrypted. The previous script is kept on the server as `homelab-backup.sh.bak-2026-11-25-core`.

**Verified.**

- A manual run reported every step ok.
- The snapshot contains NPM's `database.sqlite`, `keys.json` and `live/npm-1/fullchain.pem`, and Arcane's two databases and `arcane.env`.
- NPM's and Arcane's main databases were restored from the snapshot to a scratch directory. Both passed `PRAGMA integrity_check`, and the restored NPM database lists 13 proxy hosts.

**Still open.** Every copy is still on the same machine (finding 2).

### Replaced Portainer with Arcane

**Problem.** Portainer was to be replaced by [Arcane](https://getarcane.app/), which manages Compose projects as plain folders on disk rather than as stacks in its own database.

**Changed.**

- Portainer managed no stacks of its own, since every project was deployed with `docker compose` from a folder, so nothing needed exporting.
- Added `arcane` (`getarcaneapp/manager:v3.1.1`) to [`homelab-core`](compose/homelab-core/docker-compose.yml), on `proxy` with no published port. It can see `~/homelab` and the two project folders under `/mnt/storage` at their real paths.
- The encryption key is in `arcane.env` (mode 600, not published; see [`arcane.env.example`](compose/homelab-core/arcane.env.example)). The proxy host is `arcane.` → `arcane:3552`, with websockets on.
- Arcane sent one anonymous usage heartbeat on its first start, before it was turned off. `ANALYTICS_ENABLED=false` is now set, and its heartbeat host resolves to `0.0.0.0` inside the container.
- Removed the `portainer` service, its image, the `ptnr.` proxy host, and the UFW rule allowing 9000 from the LAN. The volume `homelab-core_portainer_data` is kept for now in case of a rollback.
- [`image-update-check.py`](scripts/image-update-check.py): release-note links for Arcane and Home Assistant, Portainer's removed. Its tag pattern already accepts `v3.1.1` and ignores `-next.N` pre-releases. The previous script is kept on the server as `image-update-check.py.bak-2026-11-25`.
- Docs: services, networking, hardening, architecture, operations, storage and backups, findings and README.

**Verified.**

- Arcane's log lists all nine projects: `homeassistant`, `homelab-core`, `immich`, `music`, `n8n`, `nextcloud`, `utilities`, `obsidian-livesync` and `vaultwarden`.
- `https://arcane.example.duckdns.org` returns 200. The admin account no longer has `requires_password_change` set, so the generated first password has been replaced.
- NPM stayed up throughout. Nothing listens on 9000, and UFW has no rule for it.

**Still open.** Delete the `homelab-core_portainer_data` volume once Arcane has been in use for a while (`docker volume rm homelab-core_portainer_data`).

### Cleared the stale AAAA record (finding 7)

**Problem.** Every hostname under the DuckDNS domain also resolved to a global IPv6 address, `2607:fb91:4c8e:8054:…`, in a prefix the host no longer has. The host's current global prefix is different, and the ISP rotates it. Nothing is reachable from the internet in any case. Clients that prefer IPv6 try the dead address first, which can stall connections. This showed up again when checking the new `ha.` host.

**Changed.** Both records were cleared through DuckDNS's update API (`clear=true`), and the A record was set back to the host's LAN address straight away. DuckDNS cannot clear only the AAAA record. The token was read from NPM's certificate settings into a root-only temporary file and deleted afterwards. It was never printed.

**Verified.**

- 1.1.1.1, 8.8.8.8 and DuckDNS's name servers `ns6` and `ns7` return only the A record for the domain and for `ha.`.
- The router's dnsmasq does the same, and `https://ha.example.duckdns.org` still returns 200.
- No cron job, systemd unit, script or container on the host updates DuckDNS.

**Still open.** If the AAAA record comes back, the router's DDNS client is sending it. Turn off IPv6 there or remove the DDNS entry.

### Added Home Assistant

**Problem.** Home Assistant was wanted on the server. Only network devices are planned (Wi-Fi, Ethernet and cloud integrations), with no Zigbee, Z-Wave or Thread radio.

**Changed.**

- New Compose project [`homeassistant`](compose/homeassistant/docker-compose.yml) in `~/homelab/homeassistant`: `homeassistant/home-assistant:2026.11.3` (Container install), `network_mode: host` so mDNS and SSDP discovery reach LAN devices. Data is in `/mnt/storage/homeassistant/config`.
- UFW: `8123/tcp` allowed from `172.16.0.0/12` only, the same pattern as UniFi's 11443, so NPM can reach it but the LAN cannot reach it directly.
- Home Assistant trusts `X-Forwarded-For` from NPM's static address `172.18.255.10` only. In this release, HTTP settings live in `.storage/http`. YAML is imported once, on first start, and an imported change is a five-minute trial that an admin must confirm. The first start ran before the proxy settings were in the YAML. Nobody had created an account yet, so the stored settings were reset to import them, then written as the confirmed (`stable`) settings, and the YAML block was removed again. Details in [services](docs/services.md#home-assistant).
- [`homelab-backup.sh`](scripts/homelab-backup.sh): a new `home assistant` step copies the config without logs and takes a consistent SQLite copy of the recorder database. The previous script is kept on the server as `homelab-backup.sh.bak-2026-11-25`.
- Docs: services, networking, hardening, storage and backups, architecture and README. The README's stale NPM and SnapOtter versions and its container count were corrected too.

**Verified.**

- The container runs. A request from inside the NPM container to the host address on 8123 with `X-Forwarded-For` set returns 302 (to onboarding). Before the fix it returned 400 ("not set-up for reverse proxies"). `.storage/http` has no pending trial, so nothing will revert.
- A manual backup run reported every step ok, including `home assistant`. The new snapshot contains `configuration.yaml`, `.storage/http` and `home-assistant_v2.db`.
- During setup, unattended-upgrades updated Docker from 29.9.2 to 29.9.3 at 16:37 and restarted the daemon. Live-restore kept every other container running. Home Assistant was being restarted at that moment and was left stopped, so it was started again.

**Follow-up the same day.** The `ha.` proxy host was added in NPM (forward to `192.168.1.10:8123`, http, websockets on, wildcard certificate, Force SSL, HSTS) and the owner account was created. `https://ha.example.duckdns.org` returns 200 with a valid certificate, plain HTTP redirects with 301, the HSTS header is present, `/api/websocket` upgrades with 101 over HTTP/1.1, and onboarding reports every step done.

### Updated NPM, Portainer and SnapOtter

**Problem.** The weekly [image update check](docs/services.md#image-update-check) reported new releases for five pinned images. SnapOtter 2.3.0 closes six security advisories that affect 2.2.0, one of them rated high. n8n (a major version, 2.36.7 to 3.4.0) and LiveSync CLI (kept on 1.0.43 on purpose) were left for later.

**Changed.**

- [`homelab-core`](compose/homelab-core/docker-compose.yml): `jc21/nginx-proxy-manager` 2.16.0 → 2.17.1, `portainer/portainer-ce` 2.45.3 → 2.45.4.
- [`utilities`](compose/utilities/docker-compose.yml): `snapotter/snapotter` 2.2.0 → 2.3.0.
- Read the release notes first. NPM 2.17 updates Certbot to 5.10, and the notes warn that DNS plugins may break. The certificate uses the DuckDNS DNS challenge. Portainer's breaking changes only affect Kubernetes shells and non-admin users. NPM was recreated on its own, as [operations](docs/operations.md#containers) requires. The previous Compose files are kept on the server with the suffix `.bak-2026-11-25`.

**Verified.**

- All three containers run the new tags. SnapOtter is healthy. NPM kept its static address `172.18.255.10`.
- Every proxy host answers through NPM with its usual status (200, 302 for sign-in redirects, 401 for CouchDB).
- `certbot plugins` in the new NPM image still lists `dns-duckdns`. NPM writes the DuckDNS credentials file just before each renewal and deletes it afterwards, so a manual `certbot renew --dry-run` fails with "credentials file not found" and does not tell you whether renewal works. The certificate is valid until 2027-01-09, so the first real renewal under 2.17.1 will happen in about two weeks.
- A health check run reports all checks passed.

**Still open.** n8n 3.x (a major version: read the migration notes before updating). LiveSync CLI stays pinned. The Immich images could not be checked this run because GHCR returned HTTP 429.

## 2026-11-04

### Hardened Docker networking against power cuts

**Problem.** The 14:01 reboot was caused by a power bump. Reviewing how Docker comes back after one turned up three more ways the proxy, or everything, could stay down:

- `docker.service` had `Requires=wait-for-internet.service`, and that unit gives up after 120 s if `pubnub.com` (a Twingate domain) does not resolve. After a power cut the modem is often slower than that, and Docker would then not start at all.
- NPM, Portainer and other containers publish ports on the LAN address. If DHCP is late, those containers fail with "cannot assign requested address" and do not retry.
- Docker's built-in address pools include `192.168.0.0/20`, which contains the LAN. A new Compose network taken from that pool would cut the host off the LAN.

The dead `twingate` service also still had a static address that `n8n` now holds (finding 5).

**Changed.**

- [`docker-override.conf`](system/docker-override.conf): Docker now only `Wants=` the network and [`wait-for-internet.service`](system/wait-for-internet.service), so it still waits up to 120 s but starts anyway. The wait now looks up `registry-1.docker.io` instead of the Twingate domain.
- [`60-nonlocal-bind.conf`](system/60-nonlocal-bind.conf): `net.ipv4.ip_nonlocal_bind` and `net.ipv6.ip_nonlocal_bind` are set to 1, so ports can be bound to the LAN address before DHCP assigns it.
- [`daemon.json`](system/docker-daemon.json): `default-address-pools` is `10.88.0.0/16` in `/24` blocks. No route on the host or the tailnet uses `10.x`. Existing networks keep their subnets. `live-restore` is on, so a Docker restart, such as an unattended upgrade, no longer restarts every container.
- Removed the `twingate` service from [`homelab-core`](compose/homelab-core/docker-compose.yml), deleted the unused `twingate/connector` image and corrected the "Twingate-only" comment (finding 5, partly).
- Docker was restarted once to load the daemon settings. The health check timer was paused during the change. The previous versions of the changed files are kept on the server with the suffix `.bak-2026-11-04`.

**Verified.**

- `dockerd --validate` accepted the new `daemon.json`. After the restart `docker info` reports live-restore enabled, and the same 21 containers are running, none unhealthy.
- A throwaway network got `10.88.0.0/24` and was then removed.
- `systemctl show docker` lists `wait-for-internet.service` under `Wants` and not under `Requires`. Both sysctls read 1.
- NPM is still on `172.18.255.10`. Every proxy host answers with its usual status, and a health check dry run reports no problems.

**Not changed.** The `proxy` network was left without an `ip_range`. Docker cannot change a network's address settings in place, so adding one means removing and recreating the network, with every stack on it down, Nextcloud AIO's included. With NPM's address at the top of the subnet, it would add little.

**Still open.** Revoke the Twingate connector tokens in the Twingate admin console, then delete `~/homelab/homelab-core/.env` (finding 5). A UPS would remove the power-cut trigger itself.

### Moved NPM's static address out of the automatic range

**Problem.** The server rebooted at 14:01. While Docker brought containers back, `navidrome` was given `172.18.0.10` on `proxy`. That is NPM's static address, so NPM failed to start ("failed to set up container networking: Address already in use") and stayed down. Every proxied service was unreachable and the health check's TLS alert fired ("Connection refused"). This had already happened once during a recreate (2026-11-03, below). The reboot showed that start order at boot can cause it too, so any reboot could take the proxy down.

**Changed.**

- Recovery first. Stopped `navidrome`, started `npm` and started `navidrome` again. It moved to `.17`.
- NPM's address in [`homelab-core`](compose/homelab-core/docker-compose.yml) is now `172.18.255.10`. Docker gives each container the lowest free address on the network, so the top of the `/16` will not be taken. Nothing else referred to the old address. Only `npm` was recreated (`docker compose up -d --no-deps npm`), with the health check timer paused for the change.
- Updated [operations](docs/operations.md), [networking](docs/networking.md), [services](docs/services.md) and [architecture](docs/architecture.md).

**Verified.**

- `npm` is on `172.18.255.10` and running.
- Every proxy host answers through NPM with its usual status: 200 for most, a login redirect from `cloud.` and `music.`, and 401 from CouchDB. The admin UI on port 81 answers.
- The certificate is still valid until 2027-01-09. A dry run of the health check shows the TLS alert as cleared, and the timer is active again.

**Still open.**

- The `twingate` service still has a static address of `172.18.0.3` in the same file and would hit the same collision if it were ever started (finding 5). (Removed later the same day, entry above.)
- The journal of the previous boot ends at 02:30. The 14:01 boot followed about 11.5 hours with no log entries, so it does not look like a clean restart, and the boot before it also ended in a crash. (The 14:01 boot followed a power bump; see the entry above.)

## 2026-11-03

### Stopped head parking on the data disk (finding 18)

**Problem.** The 4 TB data disk's firmware parked its heads after a few seconds idle, about 24 times an hour. Its load cycle count had reached 499,212, well past the roughly 300,000 this class of drive is rated for. No SMART self-test had ever been run on it.

**Changed.**

- Added [`datadisk-apm.service`](system/datadisk-apm.service), which runs `hdparm -B 254` on the disk by its `by-id` path at boot. Ubuntu's hdparm udev hook, which would apply `/etc/hdparm.conf`, skips this disk because udev does not report `ID_ATA_FEATURE_SET_APM` for it, so a `/etc/hdparm.conf` entry would not apply.
- Set [`smartd.conf`](system/smartd.conf) to run a short self-test daily at 02:00 and a long one weekly on Saturday at 03:00, with `smartd-runner` so failures reach Discord.

**Verified.**

- After a reboot at 17:29 the service had run and `hdparm -B` reported `APM_level = 254`.
- The load cycle count was 499,212 at 17:37 and still 499,212 at 18:07. At the old rate it would have risen by about 12.
- A short self-test run by hand passed with no errors.

**Still open.** The disk is still the only copy of the application data, and the photo library is not in any backup (finding 2). Plan a replacement or a mirror disk (step 4).

### Health check alerts on stopped containers (finding 3)

**Problem.** The [health check](scripts/homelab-health-check.py) caught containers that were restart-looping or unhealthy, but not one that had simply stopped and stayed down. That gap mattered more once unattended-upgrades could restart Docker on its own (entry below).

**Changed.** A container whose restart policy is `always` or `unless-stopped` and that has been stopped for `STOPPED_GRACE_MIN` (default 15) minutes or more is now reported, with its status, exit code and last log lines. The grace period keeps short maintenance from paging. Containers with no restart policy are skipped, which leaves out one-off and development containers such as `corvid-postgres-1` and the AIO-managed `nextcloud-aio-watchtower`. `IGNORE_CONTAINERS` still applies.

**Verified.**

- A throwaway container with `--restart unless-stopped`, stopped with `docker stop`, was reported with `STOPPED_GRACE_MIN=0` ("stopped for 0 min (status exited, exit code 137)"), was not reported at the default 15 minutes, and was not reported when listed in `IGNORE_CONTAINERS`. It was then removed.
- Deployed to `/usr/local/bin`. A run of `homelab-health-check.service` succeeded with "All checks passed".
- End-to-end test on Discord: a stopped throwaway container `alert-test`, checked once with `STOPPED_GRACE_MIN=0`, produced a pinged alert with its last log line. Removing it and running the service produced the "Resolved" message. Both arrived.

### Unattended-upgrades for Docker and Tailscale (finding 4)

**Problem.** unattended-upgrades only took packages from Ubuntu's own pockets. Docker Engine, containerd and the Tailscale client waited for a manual `apt upgrade`, which is how they had fallen behind in finding 4.

**Changed.** Added [`/etc/apt/apt.conf.d/52unattended-upgrades-thirdparty`](system/52unattended-upgrades-thirdparty) with two `Origins-Pattern` entries. The two repositories describe themselves differently: Docker's sets an archive (`a=resolute`) but no codename, and Tailscale's sets a codename (`n=resolute`) but no archive. So Docker is matched on `origin=Docker,archive=${distro_codename},label=Docker CE` and Tailscale on `origin=Tailscale,codename=${distro_codename}`. A first attempt that matched Docker on codename was silently ignored.

**Verified.** `unattended-upgrade --dry-run --debug` lists both patterns among the allowed origins and no longer marks either repository "not allowed". Neither has an update waiting, so the first real upgrade will show in the unattended-upgrades log.

**Side effect.** A `docker-ce` or `containerd.io` upgrade restarts the daemon and every container, around 06:00 when `apt-daily-upgrade.timer` fires. The health check alerts on a container that comes back unhealthy or restart-looping, and (since the entry above) on one that stays stopped.

### Rebooted onto the current kernel (finding 4)

**Problem.** The host was running an older kernel than the one installed, and `/var/run/reboot-required` was set. Several packages, including `docker-ce`, `containerd.io`, `openssh-server` and `tailscale`, were waiting for an upgrade.

**Changed.** unattended-upgrades installed kernel 7.0.0-42, and the host was rebooted onto it on 2026-11-03 (at 12:05, 12:10 and 17:29, the last to test the data-disk service for finding 18).

**Verified.**

- `uname -r` reports `7.0.0-42-generic`, the newest kernel in `/boot`, and `/var/run/reboot-required` is gone.
- `docker-ce`, `containerd.io`, `openssh-server` and `tailscale` are no longer upgradable. Five packages remain: three security updates that unattended-upgrades will install, and two `software-properties` updates.
- After the 17:29 reboot, every container came back up, every container with a health check reports healthy, and no systemd unit failed.

**Still open.** The Docker and Tailscale repositories were not yet covered by unattended-upgrades. Done in the entry above.

### Fixed the AIO interface port and pinned n8n and Immich (findings 8 and 14)

**Problem.**

- The Nextcloud AIO master published `8091` to container port `8092`, where nothing listens, so the AIO interface could not be reached. Maintenance needed workarounds, such as the `daily-backup.sh` call used for findings 6 and 16.
- n8n tracked `latest` and Immich tracked `release`. They were the last service images without a version pin, and the update check could not see them.

**Changed.**

- Changed the mapping to `192.168.1.10:8091:8080` in `~/homelab/nextcloud/docker-compose.yml` ([copy](compose/nextcloud/docker-compose.yml)) and recreated the master container. The Nextcloud containers kept running.
- Pinned n8n to `n8nio/n8n:2.36.7` ([Compose file](compose/n8n/docker-compose.yml)), and Immich to `IMMICH_VERSION=v3.1.0` in `~/homelab/immich/.env` ([example](compose/immich/.env.example)). Before switching, checked that each tag's registry digest matched the running image, so no version changed. Recreated both and removed the old `latest` and `release` tags.
- Added release-notes links for Immich, n8n and SnapOtter to the [update check](scripts/image-update-check.py).

**Verified.**

- `https://192.168.1.10:8091` redirects to the AIO login page.
- n8n and Immich are healthy on their pinned tags. `immich.` reports 3.1.0, and n8n's "Rocketbook → Obsidian" workflow is still active.
- A dry run of the update check now also covers n8n and Immich. It reports Immich v3.3.5, n8n 3.1.0 (a major version) and SnapOtter 2.3.0 as available.

### Locked down Vaultwarden (findings 9 and 10)

**Problem.** Vaultwarden's data directory, which holds the database and the RSA signing key, was readable by every local account (mode 755, files 644). The server also still allowed anyone who could reach it to create an account.

**Changed.**

- `chmod 700 /mnt/storage/vaultwarden/data`. The container runs as root, and so does the backup that copies the directory, so neither is affected.
- Checked the database read-only first: it holds one account, the admin's, and no pending invitations. Then set `SIGNUPS_ALLOWED=false` in the [Compose file](compose/vaultwarden/docker-compose.yml) and recreated the container.

**Verified.**

- The admin user can no longer list the directory.
- Vaultwarden is healthy and runs with `SIGNUPS_ALLOWED=false`.
- A registration attempt through NPM (`POST /identity/accounts/register/send-verification-email`) is refused with HTTP 400, "Registration not allowed or user already exists". Invitations stay enabled for adding users later.

### Host hygiene (finding 16)

**Changed.**

- **Unneeded services.** Disabled and stopped `ModemManager`, `multipathd` (with its socket), `open-iscsi` and `iscsid.socket`. The host has no modem, no multipath devices (`multipath -ll` lists nothing) and no iSCSI targets.
- **SSH.** Added [`20-no-x11.conf`](system/sshd_config.d/20-no-x11.conf) (`X11Forwarding no`) and reloaded sshd after `sshd -t`. Removed the old `authorized_keys` entry from the host's first setup. Its private key is not on the host, and the journal shows no login with it since at least 2026-10-01. The laptop and phone keys, which are the ones in use, remain.
- **Container logs.** Added `log-driver: json-file` with `max-size: 10m` and `max-file: 3` to [`daemon.json`](system/docker-daemon.json) and restarted Docker. Logs totalled 20 MB, the largest being `immich_server` at 11 MB.
- **Time zones.** Set `TZ=America/New_York` on every container in the [Compose files](compose/). That covers NPM, Portainer, Vaultwarden, CouchDB, LiveSync CLI, Navidrome, slskd, IT-Tools, SnapOtter, n8n, the Immich server, ML, Redis and Postgres, and the Nextcloud master. Immich's `.env` changed from America/Detroit, which keeps the same clock. Navidrome's Alpine image has no tzdata, so the host's `/usr/share/zoneinfo` is mounted read-only into it. The Nextcloud AIO child containers already used America/New_York.
- **Recreating the containers.** Log options and environment only apply to new containers, so every stack was recreated one at a time. The AIO children were recreated with AIO's own script, as in finding 6. NPM was recreated last and on its own, so it kept `172.18.0.10`. No images were pulled. The health check timer was paused during the work.
- **Fans.** The primary sensor chip is not detected, even with `ignore_resource_conflict=1 force_id=0x8686`, so fan speeds cannot be read. The [health check](scripts/homelab-health-check.py) now alerts when the CPU (`k10temp` Tctl) reaches 85 °C, the thermal watchdog's critical level.

**Verified.**

- Every running container has `max-size: 10m` and `max-file: 3`, and every container that has a `date` command reports EST.
- Every proxy host answers through NPM as before. n8n's "Rocketbook → Obsidian" workflow is still active, and a LiveSync round trip succeeded.
- The temperature check fires when its threshold is forced to 30 °C.

**Still open.** These need hands-on work or a decision: matched memory, a UPS, a firmware update (UEFI F50 is from 2019), a static DHCP lease for the host, and backing up NPM's proxy definitions (finding 2). Blanket resource limits were not added; Immich ML is handled under finding 15. The AIO master container reports UTC because its image has no tzdata, which does not matter here because its backup schedule is set in the AIO interface.

### Stopped publishing Nextcloud's Apache port (finding 6)

**Problem.** `nextcloud-aio-apache` published port 11000 on every interface, IPv4 and IPv6. That bypassed UFW and let anyone reach Nextcloud without going through the proxy or TLS. NPM already reached it by name on `proxy`, so the published port was not needed.

**Changed.**

- Added `APACHE_IP_BINDING: "@INTERNAL"` to the master container in `~/homelab/nextcloud/docker-compose.yml` ([copy](compose/nextcloud/docker-compose.yml)). With this value, the installed AIO version skips publishing Apache's port.
- Recreated the master container with `docker compose up -d`.
- The AIO interface is not reachable (finding 8), so the AIO containers were stopped and started with AIO's own script instead: `docker exec -e DAILY_BACKUP=0 -e STOP_CONTAINERS=1 -e START_CONTAINERS=1 -e AUTOMATIC_UPDATES=0 nextcloud-aio-mastercontainer /daily-backup.sh`. Starting deletes and recreates each container without pulling new images, so no versions changed. Nextcloud was down for a few minutes.

**Verified.**

- Every `nextcloud-aio-*` container is healthy, and nothing listens on 11000 on the host.
- `cloud.` returns 200 through NPM, and `status.php` reports 34.0.4 installed, with no maintenance mode and no database upgrade needed.
- The only Docker port still published on every interface is slskd's 50300, which is meant to be reachable by Soulseek peers.

**Still open.** Not yet checked from an outside network: whether the host's global IPv6 address answers on 50300.

### Moved IT-Tools and SnapOtter into Compose (findings 13 and 6)

**Problem.** IT-Tools and SnapOtter had been started with `docker run`, so their configuration existed only in the containers. Both published ports on every interface, IPv4 and IPv6 (8097 and 1349). SnapOtter had restart policy `no` and had been down since the reboot on 2026-10-13.

**Changed.**

- Checked that neither container had settings beyond its image defaults: environment, command and entrypoint all matched the image.
- Created the Compose project `utilities` in `~/homelab/utilities` ([Compose file](compose/utilities/docker-compose.yml)). Both services are on `proxy` with no published ports and `restart: unless-stopped`. They are pinned to the versions they were running: `corentinth/it-tools:2024.10.22-7ca5933` (the same image as `latest`) and `snapotter/snapotter:2.2.0`. SnapOtter reuses its existing volume `SnapOtter-data` as an external volume and has the network alias `snapotter`.
- Replaced the two containers. IT-Tools was down for about two minutes, because the old container was removed before the new project directory had been created.
- Pointed the NPM proxy hosts `it.` and `tools.` at `it-tools:80` and `snapotter:1349`. The change was made in NPM's database and in the generated nginx config together, and checked with `nginx -t` before reloading. The previous database and config files were backed up first.
- Deleted the two UFW rules for 8097/tcp, which had no effect, and removed the now-unused `latest` tags.

**Verified.** `it.` and `tools.` both return 200 through NPM. SnapOtter's health check reports healthy, and its data volume was reused. Nothing listens on 8097 or 1349 on the host any more. UFW now has 14 rules.

**Still open.** The update check posts SnapOtter releases (2.3.0 is already out), but it cannot read IT-Tools's date-style tag.

### Cleared the units that failed at boot (finding 12)

**Problem.** The audit found two units failing at every boot. `systemd-networkd-wait-online` timed out after 120 seconds, and `openipmi` failed because the board has no BMC.

**Changed.**

- `systemd-networkd-wait-online` needed no change. The journal shows it timed out only on the boot that ended 2026-10-13. On every boot since, it has finished within a second, because netplan's generated override (`/run/systemd/generator.late/.../10-netplan.conf`) waits for `eno1` only. `wait-for-internet.service` is kept, because `network-online.target` still does not guarantee working DNS.
- Purged `openipmi`, `ipmitool` and `libopenipmi0t64`. Nothing depended on them, and `/dev/ipmi*` does not exist.
- Emptied `NOTIFY_IGNORE_UNITS` in `/etc/discord-notify.env`, so a failure of either unit would now alert like any other.

**Verified.** `systemctl --failed` is empty and no IPMI unit files remain. On the current boot, `systemd-networkd-wait-online` took 60 ms.

### Discord alerts for failures (finding 3)

**Problem.** Nothing alerted on failure. The backup once failed silently for three weeks, and `livesync-cli` restart-looped for 40 hours without anyone noticing.

**Changed.** Alerts now go to the Discord webhook that the image update check uses, with a mention of the admin. Details are in [services](docs/services.md#alerts).

- Moved the webhook to `/etc/discord-notify.env` (root, mode 600), which all three jobs share. Added [`discord-notify.py`](scripts/discord-notify.py) to send the messages.
- **Failed units.** A global drop-in, [`service.d/10-notify-failure.conf`](system/service.d/10-notify-failure.conf), adds `OnFailure=notify-failure@%n.service` to every service. The [alert unit](system/notify-failure@.service) posts the unit's status and log, at most once an hour per unit. It skips `openipmi` and `systemd-networkd-wait-online`, which fail at every boot (finding 12).
- **Health check every 5 minutes.** [`homelab-health-check.py`](scripts/homelab-health-check.py) and [its timer](system/homelab-health-check.timer) cover:
  - containers that are restart-looping or unhealthy
  - the backup failing, or not succeeding for 26 hours
  - less than 10% free space on `/` or `/mnt/storage`
  - the NPM certificate being invalid or within 14 days of expiry

  It posts each problem once, and again when the problem clears.
- **SMART warnings.** Added [`20-discord-notify`](system/smartd-discord-notify) to `/etc/smartmontools/run.d/`.

**Verified.**

- A deliberately failing transient unit (`systemd-run ... exit 3`) produced a Discord alert within seconds.
- A throwaway container with `--restart always` that exits 1 was reported as restart-looping on the next check. Removing it produced a "Resolved" post.
- With thresholds forced past their limits (certificate 400 days, disk 99.5%, backup age 0.01 h), each check reported a problem. With normal thresholds all checks pass.
- Stopped containers that keep an old "unhealthy" status are not reported.
- The image update check still runs with the webhook moved.

- After `DISCORD_PING_USER_ID` was set, a second deliberately failing unit posted an alert that mentions the admin.

### Weekly update check for the pinned images

**Problem.** With every image pinned and Watchtower removed, nothing would show when NPM, Vaultwarden or the other pinned services had a new release, security fixes included.

**Changed.** Added [`image-update-check.py`](scripts/image-update-check.py) and [`image-update-check.timer`](system/image-update-check.timer), which runs every Monday at 09:00. It compares each running container's pinned version tag with newer tags of the same form in its registry and posts any newer releases to a Discord webhook. It never pulls or changes anything. The webhook and an ignore list (`livesync-cli:1.0.44-cli`) are in `/etc/image-update-check.env`, which only root can read. Details are in [services](docs/services.md#image-update-check).

**Verified.**

- A dry run found all seven pinned containers.
- It reported `livesync-cli` 1.0.44 as the only newer release, and nothing once that tag was ignored. That is correct: the other six were checked earlier today and are on their newest releases.
- Test cases picked the right tags. `3.5.2` matched `3.5.2.1`, `3.5.3` and `4.0.0` but not `3.5.3-nouveau`. `1.0.43-cli` skipped `-sha-` builds. `2.45.3` skipped `-alpine` and per-architecture tags.
- A run through systemd succeeded.

- With the webhook in place, a `--test` message and a sample report (run without the ignore list, so it listed `livesync-cli` 1.0.44) both reached the Discord channel. The real service run then posted nothing, as expected.

### Removed Watchtower

**Problem.** After every image it updated was pinned, Watchtower had nothing to update, but it still mounted the Docker socket read-write.

**Changed.** Stopped and removed the `watchtower` container, deleted its service from the `homelab-core` [Compose file](compose/homelab-core/docker-compose.yml), and removed the `nickfedor/watchtower` image and the `homelab-core_default` network, which only Watchtower used. The `watchtower.enable=false` labels are left on the other services; they do nothing now. Nextcloud AIO's own `nextcloud-aio-watchtower` is separate and unchanged.

**Verified.** `docker compose config` accepts the edited file, no `watchtower` container or image remains, and NPM and Portainer kept running.

### Pinned every Watchtower-managed image (finding 14)

**Problem.** Watchtower updated six containers every night at 04:00 from `latest`-style tags, with no record of the previous version to roll back to. Among them were the reverse proxy and the password manager. Earlier the same day, an update of that kind broke `livesync-cli` for about 40 hours.

**Changed.** Pinned each image to the version tag it was already running, after checking that the tag's registry digest matched the running image, so no version changed. Set each one's Watchtower label to `false`.

| Container | Was | Now |
|---|---|---|
| `npm` | `jc21/nginx-proxy-manager:latest` | `2.16.0` |
| `portainer` | `portainer/portainer-ce:latest` | `2.45.3` |
| `vaultwarden` | `vaultwarden/server:latest` | `1.37.5` |
| `couchdb` | `couchdb:3` | `3.5.3` |
| `navidrome` | `deluan/navidrome:latest` | `0.64.2` |
| `slskd` | `slskd/slskd:latest` | `0.26.2` |

The [Compose copies](compose/) match. Watchtower still runs but has nothing to update. The update procedure is in [operations](docs/operations.md).

**Problem found while doing it.** Recreating `npm` and `portainer` together made Portainer take NPM's static address `172.18.0.10`, so NPM failed to start ("Address already in use"). It was fixed by stopping Portainer, starting NPM and starting Portainer again. The reverse proxy was down for about a minute. The recovery steps are now in [operations](docs/operations.md).

**Verified.** All six containers run on their pinned tags, and Vaultwarden and slskd report healthy. Every proxy host answers through NPM with its usual status: 200 for most, a login redirect from `cloud.` and `music.`, and 401 from CouchDB. `tools.` does not answer because SnapOtter has been stopped since before this change (finding 13). A LiveSync round trip after the CouchDB restart succeeded.

**Still open.** NPM's fixed address can still be taken whenever several containers on `proxy` are recreated at the same time. (Fixed 2026-11-04, entry above.)

### Pinned livesync-cli after a broken update

**Problem.** At 04:01 on 2026-11-02, Watchtower updated `livesync-cli` from 1.0.43 to 1.0.44. The new version refuses to start `daemon` when it finds state files written by older versions ("[Legacy state] ... database and Vault owner is unknown"). Docker restarted the container in a loop more than 200 times, and the server's copy of the vault stopped syncing for about 40 hours. The vault folder did not change while the daemon was down, so no edits were left unsynced on the server.

1.0.44 only clears that check after a successful `fetch --force` or `rebuild --force`. `fetch --force` rebuilds the local copy from CouchDB, which is the authoritative copy, so it was the safe direction. It failed three times in a row, each time on a different, random set of files (377, 5 and 22), even though the vault and database copies were identical.

**Changed.**

- Backed up `cli-db/` and `vault/` before touching anything, and confirmed after the fetch attempts that `vault/` still matched the backup exactly.
- Restored `cli-db/` from that backup.
- Pinned the image to `ghcr.io/vrtmrz/livesync-cli:1.0.43-cli` and set its Watchtower label to `false`. The [Compose copy](compose/obsidian-livesync/docker-compose.yml) matches what is deployed. CouchDB is still updated by Watchtower.

**Verified.** The daemon starts, its initial replication completes, it reports "LiveSync active", and it has not restarted. A test file created in `vault/` reached CouchDB within a minute, and deleting it was synced as a deletion.

**Still open.** Move to a newer release once one has fixed the fetch failures. This is a concrete case of finding 14: unattended `latest` updates with no previous version recorded to roll back to.

### Cleaned up leftovers from retired setups (finding 11)

**Problem.** Packages, APT sources, Docker objects and firewall rules from earlier setups were still on the host. They included an unused MongoDB server listening on loopback, held back from upgrades.

**Changed.**

- Stopped and disabled `mongod`, released its hold, and purged `mongodb-org-server`, `mongodb-org-shell`, `mongodb-mongosh-shared-openssl3` and `openjdk-17-jre-headless`. Before that, a check showed only the built-in `admin`, `config` and `local` databases. Deleted `/var/lib/mongodb` and `/var/log/mongodb`.
- Removed the MongoDB 7.0 and Ubiquiti APT sources and their keyrings.
- Removed two Docker networks and four volumes that no container used. The two volumes with data were archived to a root-only folder first.
- Removed five images that no container or Compose file uses, including `containrrr/watchtower`. Images used by stopped containers or by a deployed Compose file were kept.
- Deleted the four UFW rules for ports nothing listens on (1900/udp and three rules for a retired service port). This partly fixes finding 17.

**Verified.** `apt-get update` is clean and no MongoDB packages or units remain. `docker system df` shows 0.1 GB of reclaimable images and no reclaimable volumes. `ufw status` lists 16 rules. Running containers and failed units are the same as before the cleanup.

**Still open.** `ipmitool` is left for finding 12. In finding 17, SSH is still open to anywhere and the rules for Docker-published ports still have no effect.

### Pruned the Docker build cache

**Problem.** Old image builds, mostly from the Quartus image, had left 20.9 GB of build cache, none of it used by a current build (finding 11).

**Changed.** Ran `docker builder prune -f`, which removed 66 of 75 cache entries and freed 20.7 GB.

**Verified.** `docker system df` now shows 202 MB of build cache.

### Removed the Quartus webtop

**Problem.** The Quartus FPGA desktop had been stopped since 2026-10-03 and was no longer needed. It still used 40.5 GB of images, and its deployed Compose file held a password written inline (finding 9).

**Changed.**

- Ran `docker compose down --rmi local` for the stack, which removed the container and the locally built 14.1 GB image.
- Removed the `raetro/quartus:13.0sp1` and `raetro/quartus:17.1` images (26.4 GB).
- Deleted `/mnt/storage/quartus`. The projects folder held only one empty folder.
- Its NPM proxy host had already been deleted, so nothing needed changing there.

**Verified.** `docker ps -a`, `docker images` and `docker network ls` show nothing left for Quartus, and the directory is gone.

### Lil Uzi Vert added to the leaks organiser

**Changed.** Added Lil Uzi Vert (matched by "lil uzi", "lil uzi vert" or "uzi") to [`leaks-organize.py`](scripts/leaks-organize.py), reinstalled it, and created `library/leaks/Lil Uzi Vert/`.

**Verified.** A dry run against the current downloads moved nothing, and a run through systemd succeeded.

### Folder and auto-tagging for unreleased music

**Problem.** Leaked or unreleased songs downloaded through slskd land next to official albums, usually with messy or missing tags. In Navidrome that shows up as "Unknown Artist", scattered one-song albums, or songs merged into official albums.

**Changed.**

- Installed `python3-mutagen`.
- Created `library/leaks/{Juice WRLD,Playboi Carti,Travis Scott,Yeat}`.
- Added [`leaks-organize.py`](scripts/leaks-organize.py) and [`leaks-organize.timer`](system/leaks-organize.timer), which runs every 15 minutes. It moves leak folders out of `library/soulseek/` by artist and normalises their tags. Details are in [`docs/services.md`](docs/services.md#leaks-organiser).

**Verified.**

- A dry run against the current downloads moved nothing. "Luh Leakyz Vol. 1" and the official albums were correctly ignored.
- A test folder `Carti Unreleased 2019 [FLAC 16bit]` holding a copied FLAC with its title set to "Track 07" was moved to `leaks/Playboi Carti/`. It was tagged album "Carti Unreleased 2019", title "Kid Cudi", genre Unreleased. Navidrome showed it as its own album, while the official "Whole Lotta Red" kept 24 songs. A second run changed nothing. The test file was then deleted.
- The timer's first run through systemd succeeded.

### Removed restic snapshots left over from the old hostname

**Problem.** The host's name changed from `nath-serv` to `singularity`. restic groups snapshots by host, so `forget --keep-last 3` never pruned the three `nath-serv` snapshots (2026-10-23, 2026-10-24, 2026-10-25).

**Changed.** Ran `restic forget 57654b60 fdb06452 d0cfca0d --prune`.

**Verified.** `restic check` found no errors. The repository now holds the three newest `homelab-daily` snapshots and one `homelab-music` snapshot. Only 11.5 MiB was freed, because nearly all of the old snapshots' data was shared with the newer ones.

### Music added to the nightly backup

**Problem.** Nothing under `/mnt/storage/music` was backed up. That includes the Navidrome database, which holds stars, play counts and playlists.

**Changed.** [`homelab-backup.sh`](scripts/homelab-backup.sh) has two new steps:

- **"music database"** copies Navidrome's SQLite database with the online backup API, plus the Discover Weekly state and `slskd.yml`, into staging.
- **"music library"** backs up `/mnt/storage/music/library` straight from disk as its own snapshot (tag `homelab-music`). It refuses to run if the library would leave less than 20 GB free on the NVMe that holds the repository.

Also removed a `__pycache__` directory that had been committed by mistake, and added it to `.gitignore`.

**Verified.**

- Ran `homelab-backup.service` by hand. Every step reported `ok`. The music snapshot added 2.47 GiB (124 files, 11 s), and `restic forget` still kept three snapshots per group.
- Restored `navidrome.db` from the new snapshot with `restic dump`: `integrity_check` is `ok`, with 118 songs and the 25-song Discover Weekly playlist. The music snapshot lists the same 118 FLAC files as the library on disk.

**Still open.**

- The repository is still on the same machine (see [finding 2](docs/findings.md#2-backups-do-not-protect-against-losing-the-machine)), and the library will compete with the OS for NVMe space as it grows.

### Discover Weekly playlist from ListenBrainz recommendations

**Problem.** The music server only plays what is already in the library, so it had no way to suggest new music the way Spotify's radios and Discover Weekly do.

**Changed.**

- New [`discover-weekly.py`](scripts/discover-weekly.py) at `/usr/local/bin/`, run every Monday at 08:00 by [`discover-weekly.timer`](system/discover-weekly.timer). It takes ListenBrainz's Weekly Exploration playlist and unheard recommendations, downloads 25 new songs through slskd, files them under `library/discover/<week>/`, and writes `Discover Weekly.m3u`, which Navidrome imports as a synced playlist. After 28 days it deletes the songs that weren't starred, rated 4+, or played twice. How it chooses and matches songs is in [`docs/services.md`](docs/services.md#discover-weekly-job).
- slskd's API is now also published on `127.0.0.1:5030` for the job ([Compose file](compose/music/docker-compose.yml)). slskd was recreated with no transfers in progress.
- The `music.` and `slskd.` proxy hosts were added in the NPM UI.

**Verified.**

- A dry run picked 6 songs and found FLAC sources for all of them.
- A 3-song run downloaded, moved, and listed the songs, and Navidrome logged `Adding synced playlist` for "Discover Weekly", owned by the admin user.
- The first full run, through the systemd unit, took 14 minutes and ended with 25/25 songs. Three sources rejected or stalled and the next source was used. Navidrome shows the playlist with 25 songs (75 minutes). No files or empty folders were left in `library/soulseek/`.
- The timer's next run is Monday 2026-11-09 08:00.

**Still open.** The ListenBrainz Weekly Exploration playlist last generated on 2026-09-14 and has expired, so this week's songs all came from the general recommendations. The music data is still not in the restic backup.

### Music server: Navidrome and slskd

**Problem.** Replacing a Spotify subscription needs a player, a source of music, and a way to discover new music. This change covers the first two.

**Changed.**

- New Compose project `music` at `~/homelab/music` ([Compose file](compose/music/docker-compose.yml), [`.env.example`](compose/music/.env.example)) with Navidrome 0.64.2 and slskd 0.26.2, both on the `proxy` network and labelled for Watchtower.
- Created `/mnt/storage/music/{library,navidrome,slskd,incomplete}`, owned by UID 1000. slskd downloads into `library/soulseek/`, which Navidrome rescans every 15 minutes.
- slskd shares no directories. Port 50300/tcp is published but not forwarded on the router.
- A Soulseek account was registered on first login; its credentials and the slskd UI login are in `~/homelab/music/.env` (mode 600).

**Verified.** Both containers are up and slskd reports healthy. slskd logged `Logged in to the Soulseek server`. A test search through the slskd API returned 552 files from 252 users. Navidrome's first scan found an empty library, as expected.

**Still open.** Proxy hosts `music.` and `slskd.` need to be added in the NPM UI. The Navidrome admin account has not been created yet. The music data is not in the restic backup. The ListenBrainz discovery job is still to be built.

## 2026-10-25

### Rocketbook notes filed by class and lecture

**Problem.** Every Rocketbook scan landed in `Rocketbook Inbox`, while the vault's notes are organised as `<class>/Lecture <n>/`.

**Changed.**

- The workflow's "Build note" node reads a class and lecture code from the email subject (Rocketbook Smart Title, e.g. `##DE L3a##`) or from a `##...##` code in the scanned text, and sets `class` and `lecture` properties. Rocketbook's `.pdf-<send time>` suffix is now dropped from Smart Title subjects. Re-imported, re-published, restarted n8n.
- New [`/usr/local/bin/rocketbook-filer.py`](scripts/rocketbook-filer.py), started by [`rocketbook-filer.path`](system/rocketbook-filer.path) whenever the inbox changes. It moves notes with both properties, plus their embedded scans, into `<class>/Lecture <n>/`. It accepts only existing top-level class folders and lecture values like `3` or `3a`, and creates the lecture folder if needed. n8n's mount is unchanged (inbox only).

**Verified.** The test workflow sent three fake emails:

- Subject `DE L9b pipeline test.pdf-…`: filed to `Digital Electronics/Lecture 9/` as `… DE L9b pipeline test.md` with `lecture: "9b"`.
- Default `RB …` subject: stayed in the inbox.
- `##sts lecture 9##` in the email text: filed to `Science, Tech, and Society/Lecture 9/`.

In each case the PDF moved with the note, and the journal shows one `filed … -> …` line per note. Test files and folders were removed afterwards. The real workflow is active again after the restart.

**Still open.** The exact subject format Rocketbook uses for Smart Titles has not yet been seen on a real scan.

### Rocketbook notes named by scan time

**Problem.** The first real scan arrived and was handled correctly, but Rocketbook's default subject (`RB 2026-08-26 19.41.20.pdf-10/25/2026-16.25.20`) made the file name long and unreadable, and the note was dated by the email instead of the scan.

**Changed.** "Prepare files" now recognises the default subject: the name becomes `<scan time> Rocketbook scan` and `created` is the scan time, with a new `received` field for the email time. Other subjects are unchanged. Re-imported, re-published, restarted n8n. Renamed the first scan's note and PDF to the new scheme and fixed its embed.

**Verified.** The real scan (execution 32) produced the PDF and a note with the scan's text and was synced. The test copy, run with a default-style subject, produced `2026-08-26 194120 Rocketbook scan.md` with `created: 2026-08-26T19:41:20-04:00`. n8n logged the workflow as activated after the restart.

### Rocketbook scans now go to the Obsidian vault through n8n

**Problem.** The Rocketbook workflow in n8n targeted Trilium's ETAPI, and Trilium has been removed. It had never been activated.

**Changed.**

- Exported the old workflow as a backup, then replaced it (same ID, renamed "Rocketbook → Obsidian") with the flow described in [`docs/services.md`](docs/services.md#workflow-rocketbook--obsidian). It writes files into the vault instead of calling an API; LiveSync's server client syncs them.
- Mounted the vault's `Rocketbook Inbox/` folder into n8n ([Compose file](compose/n8n/docker-compose.yml)); a backup of the previous Compose file is `~/n8n/docker-compose.yml.bak-2026-10-25` on the host.
- Imported a test copy with a manual trigger.
- Published the workflow with `n8n publish:workflow` and restarted n8n.

**Verified.**

- The test copy ran successfully. It wrote the PDF and a note with the embed, the email text and the PDF's text, and `livesync-cli` uploaded them to CouchDB. Test files were then deleted.
- n8n logged `Activated workflow "Rocketbook → Obsidian"` with no IMAP errors. No unread mail was waiting, so nothing was imported.

**Still open.** ~~End-to-end test with a real Rocketbook scan~~ (done, see above). The unused Trilium ETAPI credential ("Header Auth account") can be deleted in the n8n UI.

### Deleted the Trilium archive; phone client connected

**Changed.**

- Removed the `trilium files` step from [`homelab-backup.sh`](scripts/homelab-backup.sh) before deleting the data, so the nightly run cannot fail on a missing source (a failed step would also skip pruning). Deployed to `/usr/local/bin`.
- Deleted `/mnt/storage/trilium` (data, Trilium's own backups, Compose file). Copies remain in the existing restic snapshots until retention (last 3) rotates them out.
- The phone joined LiveSync from the Setup URI and fetched from the server.

**Verified.**

- The deployed backup script matches the repo copy, passes `bash -n`, and no longer mentions Trilium.
- CouchDB logs show the phone's initial `_changes` and `_bulk_get` reads with no database delete or rebuild; the document count rose only by normal edits (373 to 398).

**Still open.** Delete the `notes.` proxy host in the NPM UI.

### Removed Trilium; deleted the proxy test database

**Problem.** Notes now live in Obsidian with LiveSync, and the desktop client has been verified to sync in both directions, so Trilium is no longer needed. A leftover test database, `zz_proxytest`, was also sitting in CouchDB.

**Changed.**

- `docker compose down` in `/mnt/storage/trilium` removed the container; the `triliumnext/trilium` image was deleted.
- Kept `/mnt/storage/trilium` (data, Trilium's own backups, Compose file) as an archive. It stays in the nightly backup.
- Deleted the CouchDB database `zz_proxytest`.

**Verified.** `docker ps -a` shows no `trilium` container. `notes.example.duckdns.org` returns 502. CouchDB's `_all_dbs` lists only `_replicator`, `_users`, `obsidiannotes`.

**Still open.** Delete the `notes.` proxy host in the NPM UI. Decide whether to delete the Trilium archive. Phone client, when wanted.

### Restored the LiveSync database after an accidental overwrite; first client connected

**Problem.** While setting up the first Obsidian client, the setup on the device rebuilt the server database from a new, empty vault (LiveSync's "Overwrite server data" path). CouchDB was left holding only Obsidian's default `Welcome.md`. The server's plain-Markdown copy in `vault/` was unaffected.

**Changed.**

- Stopped `livesync-cli` straight away so it could not mirror the empty state into `vault/`.
- Confirmed `vault/` was still identical to the converted notes, and saved copies of it and of `couchdb-data/` before touching anything.
- Rebuilt CouchDB from `vault/` with `livesync-cli rebuild --force`, then had the client run "Reset synchronisation on this device" (fetch).
- Unlocked the remote with `livesync-cli unlock-remote` once both clients (the desktop vault and `livesync-cli`) had been accepted. A rebuild leaves the remote locked, and a locked remote refuses sync from any client the lock has not accepted.

**Verified.**

- After the rebuild, a fresh CLI fetch into an empty folder matched the original conversion (41/41 files).
- Server → device: a note created in `vault/` appeared on the desktop client.
- Device → server: an edit typed on the desktop reached CouchDB and then `vault/`.
- A deletion in `vault/` was pushed to CouchDB.
- `livesync-cli` syncs every 60 seconds (`periodicReplication`, the Setup URI default), not live, so changes reach `vault/` within about a minute.

**Still open.** Phone client; retire Trilium.

**Lesson.** On every device after the first, open the Setup URI in an empty vault and choose to fetch from the server. "Overwrite server data" / "Rebuild" replaces the server's contents with the device's vault.

### Added the `obsidian.` proxy host for LiveSync

**Changed.** Created the `obsidian.example.duckdns.org` proxy host in NPM (by hand in the UI): backend `couchdb:5984` over http, wildcard certificate, Force SSL, websockets, block common exploits, and advanced config `proxy_buffering off`, `client_max_body_size 50M`, `proxy_read_timeout 3600s`.

**Verified.**

- HTTPS presents a valid certificate; plain HTTP redirects with 301; an anonymous request gets 401 from CouchDB.
- With credentials, `/obsidiannotes` is reachable through the proxy.
- A CORS preflight from origin `app://obsidian.md` returns 204 with `Access-Control-Allow-Origin: app://obsidian.md` and credentials allowed.
- A 15-second long-poll on `_changes` was held open for the full time and not cut off by the proxy.

**Still open.** Set up the Obsidian clients from the Setup URI, then retire Trilium.

### Migrated notes from Trilium to Obsidian with Self-hosted LiveSync

**Problem.** Notes were kept in Trilium. The goal was to move them to an Obsidian vault and sync it between devices through [Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync), with this host as the sync server.

**Changed.**

- Converted the Trilium database to Markdown with a small converter, [`scripts/trilium-to-obsidian/convert.js`](scripts/trilium-to-obsidian/convert.js), run against a read-only snapshot of `document.db`. It keeps the note tree as folders, turns tables and code blocks into GFM, extracts the 7 inline images to `_attachments/` as `![[...]]` embeds, exports the one PDF file note as a `.pdf`, and renames Journal day notes to `Journal/YYYY/YYYY-MM/YYYY-MM-DD.md` to match Obsidian's daily-notes format. Each note keeps its Trilium created/modified times in front matter and as the file's mtime. Result: 34 notes (4 of them empty in Trilium too), 7 images, 1 PDF. Trilium's system notes (`_hidden`, launchers, and so on) were not exported.
- Added the Compose project [`obsidian-livesync`](compose/obsidian-livesync/docker-compose.yml) in `/mnt/storage/obsidian-livesync`: `couchdb` (CouchDB 3.5.3) and `livesync-cli`, the plugin's headless client, which mirrors the vault as plain Markdown into `vault/` on the host. Both are on `proxy` with no published ports and are labelled for Watchtower.
- Provisioned CouchDB with LiveSync's own `couchdb-init.sh` (run in a `denoland/deno` container): single node, authentication required, CORS for the Obsidian origins, raised size limits, database `obsidiannotes`.
- Generated an end-to-end encryption passphrase and persistent Setup URIs with LiveSync's `generate_setup_uri.ts`: one for clients at `https://obsidian.example.duckdns.org`, one with the same ID recovery code for the CLI at `http://couchdb:5984`. Secrets are in `secrets/` (mode 600) beside the Compose file and are not in this repo.
- Uploaded the vault with `livesync-cli rebuild`, then started the CLI daemon.
- Added `/mnt/storage/obsidian-livesync` to the nightly backup ([`homelab-backup.sh`](scripts/homelab-backup.sh)).
- Trilium is left running and unchanged until every device is on Obsidian.

**Verified.**

- Word count of the converted Markdown (12,362) matches the text of the Trilium HTML (12,243; the difference is Markdown table and list syntax). No raw `<table>`, `<figure>` or `<td>` HTML is left, and every image embed resolves to a file.
- `rebuild` reported 41 files processed, 0 failed. A separate CLI instance set up from scratch ran `fetch` into an empty folder, and `diff -r` against the source vault found no differences.
- Documents in CouchDB are ciphertext: none of the note text or file names appear in `_all_docs?include_docs=true`.
- Anonymous requests to CouchDB return 401; the provisioned settings survive a container restart.
- A file created in `vault/` reached CouchDB through the daemon, including after CouchDB was restarted.
- As root, `cp -a /mnt/storage/obsidian-livesync` (the new backup step) completes.

**Still open.**

- ~~The `obsidian.` proxy host still has to be created in the NPM UI.~~ Done, see above.
- Obsidian clients (laptop, phone) still have to be set up from the Setup URI.
- Retire Trilium once the clients are syncing: stop the container and remove the `notes.` proxy host. The data stays in the backups.
- An inactive n8n workflow ("My workflow") still targets Trilium's ETAPI for a Rocketbook inbox.

## 2026-10-13

### Disabled SSH password login (finding 19)

**Problem.** SSH was documented as key-only and `sshd_config` said `PasswordAuthentication no`, but the daemon was accepting passwords. An installer-generated drop-in, `/etc/ssh/sshd_config.d/50-cloud-init.conf`, set `PasswordAuthentication yes`, and drop-ins are read before the main file. Every login since mid-August had in fact used a password; the one authorised key did not belong to any device in use.

**Changed.**

- Generated a key on the laptop and added its public half to the admin user's `authorized_keys`, after checking that its fingerprint matched the one printed at generation.
- Confirmed a successful key-only login from the laptop before touching the server configuration, to avoid a lockout.
- Set [`50-cloud-init.conf`](system/sshd_config.d/50-cloud-init.conf) to `PasswordAuthentication no`, ran `sshd -t`, and reloaded `ssh`.

**Verified.**

- The server log shows `Accepted publickey` with the laptop key's fingerprint.
- `sudo sshd -T` reports `passwordauthentication no` and `kbdinteractiveauthentication no`.
- A probe that offers no key is refused with `Permission denied (publickey)`; before the change the same probe listed `publickey,password`.

**Still open.** Port 22 is still allowed from anywhere in UFW (finding 17), `X11Forwarding` is still on, and an unused older key is still authorised (finding 16).

### Fixed the nightly backup (finding 1)

**Problem.** `homelab-backup.service` had failed every night since 2026-09-22. The script ran `mongodump` in a Docker container, `unifi-db`, that stopped existing when UniFi moved to UniFi OS Server. Because of `set -e`, that one error aborted the run before anything was written to restic, so no service had been backed up for three weeks.

**Changed.** [`/usr/local/bin/homelab-backup.sh`](scripts/homelab-backup.sh) was rewritten around the same design:

- Removed the `mongodump` block. UniFi is now covered by copying the controller's own scheduled backup files (`.unf`) out of the UniFi OS Server volume.
- Each source runs as an independent step. A failure is logged and recorded, the remaining steps still run, and the script exits non-zero at the end so systemd marks the unit failed.
- Retention pruning is skipped after any failed step, so an incomplete run cannot push a good snapshot out of the last three.
- Staging is emptied at the start as well as the end, in case an earlier run died midway.
- A failed `pg_dump` no longer leaves an empty dump file behind.
- `umask 077` and mode 700 on the staging directory: database dumps were previously world-readable while they sat in staging.
- The script no longer contains a database password.

**Verified.**

- `systemctl start homelab-backup.service` finished with `Result=success`; all eight steps logged `ok`.
- `restic snapshots` shows a new snapshot dated 2026-10-13 (356 MiB) alongside the two newest older ones.
- `restic ls latest` contains both database dumps, the Nextcloud data directory, Vaultwarden, Trilium, and the UniFi backup file.
- `restic check` reports no errors.
- `systemctl --failed` no longer lists the backup unit. The timer next fires at 00:00.

**Still open.** The repository is still on the boot disk, the Immich photo library is still not included, SQLite files are still copied live, and nothing alerts if the job fails again (findings 2 and 3). The only UniFi backup file present is dated 2026-10-01, which points to a monthly schedule, so that copy can be weeks old; raise the frequency in the UniFi UI if that matters.

### Second audit pass with root access

Read-only. Added the live firewall rules, SMART data for all three disks, memory layout, and restic snapshot list to the docs, and opened findings 17 (firewall rule drift) and 18 (data disk past its rated load cycles).

### Initial audit and documentation

Full review of the live host. Replaced the README and added the architecture, host, networking, services, storage, hardening, and operations documents, sanitised copies of the Compose files, scripts, and system configuration, and findings 1 to 16.
