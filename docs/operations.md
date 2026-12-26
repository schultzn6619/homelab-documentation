# Operations runbook

Day-to-day procedures for this host. Paths are the real ones on the server; `~` is the admin user's home directory.

## Where things are

| Stack | Directory |
|---|---|
| `homelab-core` (NPM, Arcane) | `~/homelab/homelab-core` |
| `utilities` (IT-Tools, SnapOtter) | `~/homelab/utilities` |
| `immich` | `~/homelab/immich` |
| `nextcloud` (AIO master) | `~/homelab/nextcloud` |
| `n8n` | `~/homelab/n8n` |
| `obsidian-livesync` | `/mnt/storage/obsidian-livesync` |
| `vaultwarden` | `/mnt/storage/vaultwarden` |
| Custom scripts | `/usr/local/bin/homelab-backup.sh`, `/usr/local/bin/thermal-watchdog.sh` |
| Custom units | `/etc/systemd/system/` |

`docker compose ls -a` prints the same list with the path of each Compose file.

## Daily health check

The checks that matter most run automatically and alert on Discord (see [alerts](services.md#alerts)). This list is for a manual look.

```bash
systemctl --failed                                   # should be empty
docker ps -a --format 'table {{.Names}}\t{{.Status}}' # everything Up, healthy where reported
df -h / /mnt/storage
cat /sys/block/bcache0/bcache/state                  # clean or dirty, never inconsistent
systemctl status homelab-backup.service | head -5    # last backup result
tailscale status
sensors | grep Tctl
ls /var/run/reboot-required 2>/dev/null              # present = reboot pending
```

Web checks: each hostname in the [proxy host table](networking.md#reverse-proxy-hosts) should load over HTTPS with a valid certificate.

## Start, stop, restart

```bash
cd <stack directory>
docker compose ps
docker compose up -d          # create or update to match the file
docker compose restart <svc>
docker compose logs -f --tail 100 <svc>
docker compose down           # stop and remove containers; volumes and bind mounts are kept
```

Start order after a full stop: `homelab-core` first, because it creates the external `proxy` network that every other stack requires. The others can follow in any order.

Exceptions:

- **Nextcloud:** start and stop the application containers from the AIO interface. `docker compose` in `~/homelab/nextcloud` only manages the master container. The interface is at `https://192.168.1.10:8091` (self-signed certificate), reached by address and port rather than through the proxy. Without the interface, `docker exec -e DAILY_BACKUP=0 -e STOP_CONTAINERS=1 -e START_CONTAINERS=1 -e AUTOMATIC_UPDATES=0 nextcloud-aio-mastercontainer /daily-backup.sh` stops and recreates the containers without updating them.
- **IT-Tools and SnapOtter:** Compose project `utilities` in `~/homelab/utilities`.
- **UniFi OS Server:** `sudo systemctl restart uosserver`.

## Reboot

```bash
ls /var/run/reboot-required && cat /var/run/reboot-required.pkgs
cat /sys/block/bcache0/bcache/dirty_data     # let writeback settle if large
sudo reboot
```

After boot:

```bash
findmnt /mnt/storage                 # the data volume must be mounted
systemctl --failed
docker ps -a --format 'table {{.Names}}\t{{.Status}}'
systemctl is-active uosserver tailscaled thermal-watchdog
ethtool -k eno1 | grep rx-udp-gro-forwarding     # on
```

If `/mnt/storage` did not mount, stop the stacks that bind-mount it before they write into empty directories on the root disk, fix the mount, then start them again.

## UPS

```bash
apcaccess status                     # STATUS, BCHARGE, TIMELEFT, LOADPCT
tail /var/log/apcupsd.events         # outage history
sudo UPS_TEST=1 /usr/local/bin/ups-notify.sh onbattery   # test alert
```

To test an outage, unplug the UPS from the wall for about 30 seconds. `STATUS` should change to `ONBATT` and back.

## Updates

### Operating system

```bash
sudo apt update && apt list --upgradable
sudo apt upgrade
```

Unattended-upgrades handles Ubuntu's own pockets and, since 2026-11-03, the Docker and Tailscale repositories ([`52unattended-upgrades-thirdparty`](../system/52unattended-upgrades-thirdparty)). It runs from `apt-daily-upgrade.timer`, around 06:00. Upgrading `docker-ce` restarts the daemon and every container, so a Docker release causes a short outage of every service that morning. Kernel updates still need a manual reboot.

### Containers

| Stack | Procedure |
|---|---|
| NPM, Arcane, Home Assistant, Vaultwarden, CouchDB, Navidrome, slskd | Pinned to a version tag. The [weekly image update check](services.md#image-update-check) posts new releases to Discord. Read the release notes, change the tag in the Compose file, `docker compose pull <service> && docker compose up -d <service>`. Recreate NPM on its own, not together with other containers on `proxy` (see below) |
| LiveSync CLI | Pinned to a version tag. Back up `cli-db/` and `vault/`, change the tag in `/mnt/storage/obsidian-livesync/docker-compose.yml`, `docker compose up -d livesync-cli`, and check the log reaches "LiveSync active" |
| Immich | Read the release notes for breaking changes, then `cd ~/homelab/immich && docker compose pull && docker compose up -d` |
| Nextcloud | AIO interface, "Update containers". Take a backup first |
| n8n | `cd ~/homelab/n8n && docker compose pull && docker compose up -d` |
| IT-Tools, SnapOtter | Pinned to a version tag in `~/homelab/utilities/docker-compose.yml`. Change the tag, then `docker compose pull && docker compose up -d`. The update check covers SnapOtter. IT-Tools's date-style tag is not recognised, but its upstream has not published since 2024 |
| UniFi OS Server | Automatic through `uosserver-updater.service` |

NPM has a static address on `proxy`, `172.18.255.10`. Every other container there gets the lowest free address, so they never reach it. Until 2026-11-04 it was `172.18.0.10`, which other containers took during reboots and recreates. If NPM ever fails to start with "Address already in use", run `docker network inspect proxy` to find the container holding its address, stop that container, `docker start npm`, then start the other container again.

Clean up afterwards:

```bash
docker image prune        # dangling images
docker system df          # see what is reclaimable before pruning more
```

## Backups

```bash
systemctl list-timers homelab-backup.timer
journalctl -u homelab-backup.service -n 50
sudo systemctl start homelab-backup.service      # run now

sudo -i
export RESTIC_REPOSITORY=/var/backups/restic-repo RESTIC_PASSWORD_FILE=/root/.restic-password
restic snapshots
restic check
```

Restore steps are in [storage and backups](storage-and-backups.md#restore).

## Certificates

Nginx Proxy Manager renews the wildcard certificate automatically. If renewal fails, check the DuckDNS token in the certificate's settings in the NPM UI and that the host can reach DuckDNS and Let's Encrypt. Current expiry:

```bash
docker exec npm openssl x509 -in /etc/letsencrypt/live/npm-1/cert.pem -noout -enddate
```

## Adding a service

1. Create a directory with a `docker-compose.yml`. Attach the service to the external `proxy` network and publish no ports:

   ```yaml
   services:
     app:
       image: example/app:1.2.3
       container_name: app
       restart: unless-stopped
       networks: [proxy]
   networks:
     proxy:
       external: true
   ```

2. `docker compose up -d`.
3. In NPM add a proxy host `app.example.duckdns.org` pointing at `app:<port>`, select the wildcard certificate, and enable Force SSL.
4. No DNS change is needed if the router has a wildcard override for the domain.
5. Decide where its data lives (`/mnt/storage/<app>` for bulk data) and add it to the backup script.
6. Add it to [services](services.md) and copy the Compose file into [`compose/`](../compose).

## Troubleshooting quick reference

| Symptom | First checks |
|---|---|
| A hostname returns 502 | Is the backend container running (`docker ps -a`)? Is it on the `proxy` network? Does the NPM proxy host use the right name and port? |
| No hostname resolves remotely | `tailscale status` on the client; Split DNS entry for the domain in the Tailscale admin console; router reachable through the subnet route |
| Hostnames resolve but connections stall | Client preferring an IPv6 answer. See [finding 7](findings.md#7-stale-aaaa-record-in-public-dns) |
| `address already in use` when starting a container | Another container holds a static address on `proxy`. `docker network inspect proxy` |
| Containers fail at boot with DNS errors | `systemctl status wait-for-internet`; uplink may have taken longer than 120 s. Docker starts anyway after the wait, and most containers retry once DNS works |
| Immich unresponsive under load | `tail /var/log/thermal-watchdog.log`; containers may be paused. `docker unpause immich_server immich_machine_learning` once cool |
| Slow or erroring storage | `dmesg | grep -iE 'bcache|ext4|ata'`, bcache `state`, `sudo smartctl -a /dev/sdb` |
| UniFi devices show offline | `systemctl status uosserver`; port 8080 reachable from the device's network; device inform URL is `http://192.168.1.10:8080/inform` |
| Remote throughput poor | `tailscale netcheck`; `tailscale status` shows whether the path is direct or relayed |
