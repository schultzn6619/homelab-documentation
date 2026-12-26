# Audit findings

Results of a full review of the live host on **2026-10-13**, roughly ordered by priority. Items 17 to 19 were added after a second pass with root access; 19 was published once it had been fixed. Each item states what was observed, why it matters, and a recommended fix. Fixes are recorded in the [changelog](../CHANGELOG.md) as they are made, and the status column below is kept current.

| # | Finding | Priority | Status |
|---|---|---|---|
| 1 | [Nightly backups have been failing since 2026-09-22](#1-nightly-backups-have-been-failing-since-2026-09-22) | High | **Fixed 2026-10-13** |
| 2 | [Backups do not protect against losing the machine](#2-backups-do-not-protect-against-losing-the-machine) | High | Partly fixed 2026-12-20 |
| 3 | [Nothing alerts on failure](#3-nothing-alerts-on-failure) | High | **Fixed 2026-11-03** |
| 4 | [Reboot pending for a kernel update](#4-reboot-pending-for-a-kernel-update) | Medium | **Fixed 2026-11-03** |
| 5 | [`homelab-core` Compose file has drifted from what is deployed](#5-homelab-core-compose-file-has-drifted-from-what-is-deployed) | Medium | Partly fixed 2026-11-04 |
| 6 | [Three containers publish ports on every interface](#6-three-containers-publish-ports-on-every-interface) | Medium | **Fixed 2026-11-03** |
| 7 | [Stale AAAA record in public DNS](#7-stale-aaaa-record-in-public-dns) | Medium | **Fixed 2026-11-25** |
| 8 | [Nextcloud AIO admin interface is not reachable](#8-nextcloud-aio-admin-interface-is-not-reachable) | Medium | **Fixed 2026-11-03** |
| 9 | [Credentials written inline](#9-credentials-written-inline) | Medium | **Fixed 2026-11-03** |
| 10 | [Vaultwarden still allows sign-ups](#10-vaultwarden-still-allows-sign-ups) | Medium | **Fixed 2026-11-03** |
| 11 | [Leftovers from retired setups](#11-leftovers-from-retired-setups) | Low | **Fixed 2026-11-03** |
| 12 | [Two units fail at every boot](#12-two-units-fail-at-every-boot) | Low | **Fixed 2026-11-03** |
| 13 | [Unmanaged and stopped containers](#13-unmanaged-and-stopped-containers) | Low | **Fixed 2026-11-03** |
| 14 | [Update coverage and image pinning are uneven](#14-update-coverage-and-image-pinning-are-uneven) | Low | **Fixed 2026-11-03** |
| 15 | [Thermal watchdog matches more than it should](#15-thermal-watchdog-matches-more-than-it-should) | Low | **Fixed 2026-12-26** |
| 16 | [Minor host hygiene](#16-minor-host-hygiene) | Low | Partly fixed 2026-11-03 |
| 17 | [Firewall rules have drifted](#17-firewall-rules-have-drifted) | Medium | Partly fixed 2026-11-03 |
| 18 | [Data disk is past its rated load cycles](#18-data-disk-is-past-its-rated-load-cycles) | Medium | Partly fixed 2026-11-03 |
| 19 | [SSH password login was enabled by a drop-in](#19-ssh-password-login-was-enabled-by-a-drop-in) | High | **Fixed 2026-10-13** |
| 20 | [Host froze during the NVMe self-test](#20-host-froze-during-the-nvme-self-test) | High | Partly fixed 2026-11-27 |
| 21 | [Cache SSD timeout took the data filesystem read-only](#21-cache-ssd-timeout-took-the-data-filesystem-read-only) | High | Partly fixed 2026-12-20 |

---

## 1. Nightly backups have been failing since 2026-09-22

> **Fixed 2026-10-13.** The script was rewritten without the dead `mongodump` step and with independent steps; a full run succeeded and `restic check` is clean. See the [changelog](../CHANGELOG.md#fixed-the-nightly-backup-finding-1). The description below is kept as the record of what was wrong.

**Observed.** `homelab-backup.service` has exited with status 1 on 22 consecutive nights. The last successful run, and the newest of the three restic snapshots, is from 2026-09-21.

```
homelab-backup.sh: Error response from daemon: No such container: unifi-db
```

The script runs `mongodump` inside a Docker container called `unifi-db`. That container went away around 2026-09-21, when UniFi moved to UniFi OS Server. Because the script uses `set -e`, it stops at that line. The two PostgreSQL dumps before it succeed and are left in staging every night, but the Vaultwarden, Trilium, and Nextcloud copies and the `restic backup` after it never run.

**Impact.** No service has had a backup for three weeks, including the password manager.

**Fix.**

1. Remove the `mongodump` and `docker cp` block from `/usr/local/bin/homelab-backup.sh`.
2. Back up UniFi from its own scheduled backup files instead (Settings, System, Backups in the UniFi UI), by adding the directory they are written to as a staging source, or by downloading a backup after significant changes.
3. Run `sudo systemctl start homelab-backup.service` and confirm with `restic snapshots`.
4. Make each source independent so that one failure cannot cancel the rest: wrap each step in a function, record failures, continue, and exit non-zero at the end.

## 2. Backups do not protect against losing the machine

**Observed.**

- The restic repository is at `/var/backups/restic-repo` on the NVMe, the same disk as the operating system and in the same chassis as the data.
- *Fixed 2026-12-20:* Immich's photo and video library (17 GB, the only irreplaceable bulk data) was not in the backup, only its database. The originals are now backed up in place (step 3).
- *Fixed 2026-11-25:* n8n, Nginx Proxy Manager and Arcane (Portainer's replacement) were not included. All three are now.
- *Fixed 2026-12-21:* retention was three snapshots, so three days of history. It is now 7 daily, 4 weekly and 6 monthly (step 5).
- *Fixed 2026-12-26:* Vaultwarden and Trilium (since removed) were copied with `cp -a` while running. A SQLite database copied mid-write with its WAL file can be inconsistent.
- Nextcloud's data directory is first copied in full to staging on the NVMe and then stored again in the repository on the same disk, so it needs twice its size in free space on the root filesystem as it grows.
- *Done 2026-12-26:* no restore had been tested. Files and databases now restore correctly to a scratch area.

**Impact.** A failed NVMe loses the OS and all backups together. Theft, fire, or a power-supply fault loses everything. The data tier is a single HDD behind a single cache SSD, so backups are the only redundancy it has.

**Fix.**

1. Add a second restic repository off the host: an external USB disk, another machine over SFTP, or an object-storage bucket. restic encrypts client-side, so an untrusted remote is acceptable. `restic copy` can replicate the local repo.
2. Back up `/mnt/storage` paths directly with restic rather than copying to staging first. Keep staging only for database dumps.
3. Include `/mnt/storage/immich/library` (*done 2026-12-20*), `/mnt/storage/n8n` (*done 2026-11-25*), the Compose directories with their `.env` files, `/usr/local/bin/*.sh`, and `/etc/systemd/system/*.service|*.timer`.
4. For SQLite services use `sqlite3 <db> ".backup '<dest>'"`, or stop the container for the copy.
5. Use a time-based retention policy, for example `--keep-daily 7 --keep-weekly 4 --keep-monthly 6` (*done 2026-12-21*).
6. Schedule a quarterly restore test into a scratch directory.

## 3. Nothing alerts on failure

> **Fixed 2026-11-03.** Failed units, SMART warnings, container restart loops, backup age, disk space and certificate expiry now alert on Discord. See [alerts](services.md#alerts) and the [changelog](../CHANGELOG.md#discord-alerts-for-failures-finding-3). The description below is kept as the record of what was wrong.

**Observed.** The backup failed silently for three weeks. `smartd` is configured to mail `root`, but the host has no mail transport. There is no monitoring of units, disks, certificates, or container health.

**Fix.** The lightest option is a push notification on unit failure:

```ini
# /etc/systemd/system/notify-failure@.service
[Unit]
Description=Notify on failure of %i

[Service]
Type=oneshot
ExecStart=/usr/local/bin/notify.sh "%i failed on %H"
```

Add `OnFailure=notify-failure@%n.service` to `homelab-backup.service` and `thermal-watchdog.service`, and have `notify.sh` post to ntfy, a chat webhook, or an existing n8n webhook. A dead-man's-switch check (for example a healthchecks-style ping at the end of a successful backup) also catches the case where the timer never fires. Point `smartd` at the same script with `-M exec`.

## 4. Reboot pending for a kernel update

> **Fixed 2026-11-03.** The host runs kernel 7.0.0-42, the newest installed, and no reboot is pending. `docker-ce`, `containerd.io`, `openssh-server` and `tailscale` are no longer listed as upgradable, and unattended-upgrades now also installs updates from the Docker and Tailscale repositories. See the [changelog](../CHANGELOG.md#rebooted-onto-the-current-kernel-finding-4) and [the follow-up](../CHANGELOG.md#unattended-upgrades-for-docker-and-tailscale-finding-4). The description below is kept as the record of what was wrong.

**Observed.** `/var/run/reboot-required` is present. Kernel 7.0.0-38 is installed; 7.0.0-34 has been running for 17 days. 19 packages are upgradable, including `openssh-server`, `docker-ce`, `containerd.io`, and `tailscale`, which unattended-upgrades does not handle because they are outside its allowed origins or held back.

**Fix.** `sudo apt upgrade`, then reboot following the [runbook](operations.md#reboot). Consider adding the Docker and Tailscale origins to `Unattended-Upgrade::Allowed-Origins`, or schedule a monthly maintenance window.

## 5. `homelab-core` Compose file has drifted from what is deployed

> **Partly fixed 2026-11-04.** The `twingate` service and the `twingate/connector` image are gone and the comments are corrected, so a plain `docker compose up -d` in `homelab-core` is safe again. Still to do: revoke the connector tokens in the Twingate admin console, then delete `.env`, which now holds only those tokens. See the [changelog](../CHANGELOG.md#hardened-docker-networking-against-power-cuts). The description below is kept as the record of what was wrong.

**Observed.** [`compose/homelab-core/docker-compose.yml`](../compose/homelab-core/docker-compose.yml) still defines a `twingate` connector with a static address of `172.18.0.3` on `proxy`. No such container exists; remote access moved to Tailscale. The address `172.18.0.3` is now held by `n8n`. Comments in the file still describe the NPM admin UI as "Twingate-only access".

**Impact.** A plain `docker compose up -d` in that directory would try to create the connector and fail with "address already in use". The `.env` file still holds Twingate tokens.

**Fix.** Delete the `twingate` service and its `.env` entries, revoke the connector tokens in the Twingate admin console, remove the unused `twingate/connector` image, and correct the comments.

## 6. Three containers publish ports on every interface

> **Fixed 2026-11-03.** None of the three publishes a port any more; NPM reaches each by name on `proxy`. IT-Tools and SnapOtter moved into Compose (finding 13). Nextcloud's master container has `APACHE_IP_BINDING=@INTERNAL`. See the [changelog](../CHANGELOG.md#stopped-publishing-nextclouds-apache-port-finding-6). The only port still published on every interface is slskd's Soulseek peer port 50300, which is intentional and not forwarded on the router. The description below is kept as the record of what was wrong.

**Observed.**

| Container | Published as |
|---|---|
| `it-tools` | `0.0.0.0:8097` and `[::]:8097` |
| `SnapOtter` | `0.0.0.0:1349` and `[::]:1349` |
| `nextcloud-aio-apache` | `0.0.0.0:11000` and `[::]:11000` |

Every other published port is bound to the LAN address. Docker-published ports bypass UFW, Docker's IPv6 NAT is enabled, and the host holds a global IPv6 address. Whether these ports can be reached from the internet over IPv6 therefore depends entirely on the upstream routers' IPv6 firewalls, not on anything configured on this host. These three services also answer on the Tailscale interface without going through the proxy or TLS.

**Fix.**

- Move IT-Tools and SnapOtter into a Compose file on the `proxy` network with no published ports, and point their proxy hosts at `it-tools:80` and `SnapOtter:1349`.
- For Nextcloud, set `APACHE_IP_BINDING` on the master container (`127.0.0.1`, or leave unpublished since NPM reaches it by name on `proxy`), then stop and start the containers from the AIO interface.
- Confirm from an outside network that the host's global IPv6 address does not answer on those ports. If IPv6 is not needed for containers, remove `"ipv6": true` and `"ip6tables": true` from `daemon.json`.

## 7. Stale AAAA record in public DNS

> **Fixed 2026-11-25.** The AAAA record was cleared through DuckDNS's update API and the A record set again. Public resolvers, DuckDNS's own name servers and the router now return only the IPv4 address. No updater on the host sends an address to DuckDNS. See the [changelog](../CHANGELOG.md#cleared-the-stale-aaaa-record-finding-7). The description below is kept as the record of what was wrong.

**Observed.** The DuckDNS domain's public AAAA record points to a global IPv6 address in a prefix the host no longer has. The A record correctly points to the LAN address.

**Impact.** Clients that prefer IPv6 try the dead address first and wait for a timeout before falling back to IPv4, which looks like intermittent slowness. It also publishes a previous address of the host for no benefit.

**Fix.** Clear the record with DuckDNS's update API (`clear=true` removes both records; then set the IPv4 value again), and make sure no updater script or router DDNS client is still sending an IPv6 address.

## 8. Nextcloud AIO admin interface is not reachable

> **Fixed 2026-11-03.** The mapping is now `192.168.1.10:8091:8080`, and the interface's login page loads. See the [changelog](../CHANGELOG.md#fixed-the-aio-interface-port-and-pinned-n8n-and-immich-findings-8-and-14). The description below is kept as the record of what was wrong.

**Observed.** The Compose file publishes `192.168.1.10:8091` to container port `8092`. The AIO master container listens on 80, 8080, and 8443; nothing listens on 8092, and connections to 8091 are refused. The interface answers only on the container's own address.

**Impact.** Nextcloud updates, AIO backups, and container start and stop cannot be driven from a browser without a workaround.

**Fix.** Change the mapping to `"192.168.1.10:8091:8080"` and run `docker compose up -d` in `~/homelab/nextcloud`. The interface is then at `https://192.168.1.10:8091` with a self-signed certificate. Reach it by address and port, as AIO expects, rather than through the reverse proxy.

## 9. Credentials written inline

> **Fixed 2026-11-03.** On 2026-10-13 the backup script lost its password and staging became root-only (`umask 077`, mode 700). On 2026-11-03 `/mnt/storage/vaultwarden/data` became mode 700. The Quartus Compose file is gone with the Quartus webtop. See the [changelog](../CHANGELOG.md#locked-down-vaultwarden-findings-9-and-10). The description below is kept as the record of what was wrong.

**Observed.**

- `/usr/local/bin/homelab-backup.sh` (mode 755) contains a database password on the `mongodump` command line.
- Database dumps in `/var/backups/staging` are created world-readable (644 in a 755 directory).
- Vaultwarden's data directory, including its database and RSA signing key, is world-readable on the host.

**Impact.** Any local account or any process that can read the host filesystem can read these. Only two local accounts exist, so exposure is limited, but the files should not rely on that.

**Fix.** Removing the `mongodump` block (finding 1) removes the password from the backup script. Add `umask 077` at the top of the backup script and `chmod 700 /var/backups/staging`. `chmod 700 /mnt/storage/vaultwarden/data`.

## 10. Vaultwarden still allows sign-ups

> **Fixed 2026-11-03.** `SIGNUPS_ALLOWED=false`; a registration attempt is now refused. See the [changelog](../CHANGELOG.md#locked-down-vaultwarden-findings-9-and-10). The description below is kept as the record of what was wrong.

**Observed.** `SIGNUPS_ALLOWED=true`, with a comment saying to turn it off after creating the account.

**Impact.** Anyone who can reach the service on the LAN or tailnet can create an account on the password manager.

**Fix.** Set `SIGNUPS_ALLOWED=false` and `docker compose up -d`. Use invitations for any additional users. Consider setting `ADMIN_TOKEN` (as an Argon2 hash) only if the admin page is needed.

## 11. Leftovers from retired setups

> **Fixed 2026-11-03.** The host MongoDB, OpenJDK 17, the MongoDB and Ubiquiti APT sources, the unused Docker images, networks and volumes, the build cache, and the four stale UFW rules were removed. See the [changelog](../CHANGELOG.md#cleaned-up-leftovers-from-retired-setups-finding-11). The description below is kept as the record of what was wrong.

**Observed.**

- A MongoDB 7.0 server (`mongod`, package on hold) runs on the host on loopback with an essentially empty data directory and no client connections. UniFi OS Server bundles its own database and does not use it.
- The Ubiquiti APT source and `openjdk-17-jre-headless` remain from a native UniFi install.
- Two Docker networks with no containers, four volumes with no containers, and images for retired stacks. `docker system df` reports 26.6 GB of reclaimable images and 17.2 GB of build cache.
- An unused `containrrr/watchtower` image.
- UFW still has rules for services that no longer exist (finding 17).

**Fix.** After checking nothing depends on them:

```bash
sudo systemctl disable --now mongod && sudo apt purge mongodb-org-server mongodb-org-shell
sudo rm /etc/apt/sources.list.d/100-ubnt-unifi.sources /etc/apt/sources.list.d/mongodb-org-7.0.sources
docker network prune
docker volume ls -f dangling=true      # review, then remove by name
docker image prune -a                  # removes every image not used by a container
docker builder prune
sudo ufw status numbered               # delete rules for retired ports
```

Images referenced by a stopped container are kept by `docker image prune -a`. Review what each command lists before confirming.

## 12. Two units fail at every boot

> **Fixed 2026-11-03.** `systemd-networkd-wait-online` had already stopped failing: on every boot since 2026-10-13 it has finished within a second, because netplan's generated override waits for `eno1` only. `openipmi`, `ipmitool` and `libopenipmi0t64` were purged. See the [changelog](../CHANGELOG.md#cleared-the-units-that-failed-at-boot-finding-12). The description below is kept as the record of what was wrong.

**Observed.**

- `systemd-networkd-wait-online.service` times out after 120 seconds. Boot is delayed by two minutes and `network-online.target` is not a reliable signal, which is why `wait-for-internet.service` exists.
- `openipmi.service` fails because the board has no BMC.

**Fix.** For the first, find which link never reaches "configured" with `networkctl status -a`. Usually the cure is to mark non-essential links as optional in netplan (`optional: true`) or to override the unit to wait for one interface: `ExecStart=/usr/lib/systemd/systemd-networkd-wait-online --interface=eno1 --timeout=30`. For the second, `sudo apt purge openipmi ipmitool`.

## 13. Unmanaged and stopped containers

> **Fixed 2026-11-03.** IT-Tools and SnapOtter now run from the Compose project `utilities` on the `proxy` network, pinned to version tags, with restart policy `unless-stopped`. SnapOtter is running again with its existing data. See the [changelog](../CHANGELOG.md#moved-it-tools-and-snapotter-into-compose-findings-13-and-6). IT-Tools is still unmaintained upstream. The description below is kept as the record of what was wrong.

**Observed.**

- `it-tools` and `SnapOtter` were created with `docker run`. Their configuration exists only in the running containers.
- `SnapOtter` has restart policy `no` and will stay down after the next reboot.
- The `it-tools` image has not been updated upstream in two years.

**Fix.** Put both `docker run` services into Compose (see finding 6).

## 14. Update coverage and image pinning are uneven

> **Fixed 2026-11-03.** Every service image is pinned to a version tag or a digest and updated by hand. Watchtower has been removed, and a [weekly update check](services.md#image-update-check) reports new releases. The exception is the Nextcloud AIO master, which manages its own updates. See the changelog entries for [the Watchtower images](../CHANGELOG.md#pinned-every-watchtower-managed-image-finding-14) and for [n8n and Immich](../CHANGELOG.md#fixed-the-aio-interface-port-and-pinned-n8n-and-immich-findings-8-and-14). The description below is kept as the record of what was wrong.

**Observed.** Watchtower updates four containers unattended, all on the `latest` tag, including the reverse proxy and the password manager. `n8n` tracks `latest` but is not labelled, so it only changes when pulled by hand. Immich tracks `release`. Only two images are pinned by digest.

**Impact.** A breaking upstream release lands at 04:00 with no review and no recorded previous version to roll back to. Until 2026-10-13 backups were not running, so there was no pre-update restore point either.

**Fix.** Pin a version tag for anything stateful and let Watchtower follow patch releases only, or switch Watchtower to notify-only (`WATCHTOWER_MONITOR_ONLY=true`) and update by hand. At minimum, run the backup before the update window: the timer already fires at 00:00, four hours ahead of Watchtower, once it works again.

## 15. Thermal watchdog matches more than it should

> **Fixed 2026-12-26.** The watchdog limits the ML container instead of host processes and logs to the journal. See the [changelog](../CHANGELOG.md#fixed-the-thermal-watchdog-throttling-every-python-process-finding-15). The description below is kept as the record of what was wrong.

**Observed.** In the warning tier the script throttles `$(pgrep -f python3)`, which is every Python process on the host, including `fail2ban`, `unattended-upgrades`, and `networkd-dispatcher`, not only Immich's ML workers. It clears the throttle with `pkill -f cpulimit`. The log file has no rotation. The watchdog last acted on 2026-08-21.

**Fix.** Limit the container instead of host processes, which also removes the need for `cpulimit`:

```bash
docker update --cpus 6 immich_machine_learning    # throttle
docker update --cpus 12 immich_machine_learning   # clear
```

Or set a permanent `cpus:` limit on the ML service in the Compose file so the watchdog is only a last resort. Log with `logger -t thermal-watchdog` so entries go to the journal.

## 16. Minor host hygiene

> **Partly fixed 2026-11-03.** See the [changelog](../CHANGELOG.md#host-hygiene-finding-16).
>
> - **Done:** the unneeded services are disabled, X11 forwarding is off, the old SSH key is removed, container logs are capped, and every container uses America/New_York. Fan speeds cannot be read in software, so the health check now alerts on CPU temperature instead.
> - **Still open, and need hands-on or a decision:** memory, the UPS, the firmware, a static DHCP lease, and backing up the proxy host definitions (finding 2).
> - **Not done on purpose:** blanket container resource limits. The one container that needs a limit is Immich's ML container, which finding 15 covers.

- **Memory:** the four 8 GB modules come from two different kits and run at 2666 MT/s. It works, but a matched set at its rated profile would be faster and is the first thing to rule out if unexplained instability appears.
- **Unsafe shutdowns:** the NVMe has recorded 160 over its life. With a writeback cache in front of the data disk, a small UPS with a clean-shutdown hook is worth considering.
- **Firmware:** UEFI F50 is from 2019. Later releases for this board carry AGESA security and stability fixes.
- **Unneeded services:** `ModemManager`, `multipathd`, and `open-iscsi` are enabled by default and serve no purpose here. `sudo systemctl disable --now ModemManager multipathd open-iscsi iscsid.socket`.
- **SSH:** `X11Forwarding yes` is not needed on a headless server. The admin user's `authorized_keys` also still holds an older key whose private half is not on any device in use; remove it.
- **Container logs:** the json-file driver has no size limit. Add `"log-driver": "json-file", "log-opts": {"max-size": "10m", "max-file": "3"}` to `daemon.json`.
- **Resource limits:** no container has memory or CPU limits.
- **Host address:** the LAN address comes from DHCP while Compose files and proxy hosts hard-code it. Make sure the router has a static lease for it. *Confirmed 2026-11-25: the router has a static lease for the host.*
- **Time zones:** containers do not all set the same `TZ` as the host; align them so logs and schedules agree.
- **Fan monitoring:** only the motherboard's secondary sensor chip is detected and its fan inputs read 0 RPM, so a failed fan would only show up as temperature.
- **Proxy host definitions** exist only in the NPM volume. Back that volume up (finding 2) or export the configuration. *Done 2026-11-25: the NPM volumes are in the nightly backup.*

## 17. Firewall rules have drifted

> **Partly fixed 2026-11-03.** The four rules for ports nothing listens on were deleted (finding 11), and the two no-effect rules for 8097 when IT-Tools stopped publishing it (finding 13), leaving 14 rules. The SSH scoping and the no-effect rules for Docker-published ports are still open.

**Observed.** UFW is active with default-deny inbound and 20 rules. The full table is in [hardening](hardening.md#firewall-ufw).

- SSH (22/tcp) is allowed from anywhere on IPv4 and IPv6. Every other host service is scoped to the LAN or to Tailscale.
- Eight rules cover ports that Docker publishes (80, 81, 443, 9000, 8091, 8097). The two for 8097 were deleted on 2026-11-03 when IT-Tools stopped publishing it, and the one for 9000 on 2026-11-25 when Portainer was replaced by Arcane. They have no effect, because Docker's rules are evaluated first, and they give a false impression that those ports are filtered.
- Four rules are for ports nothing listens on any more.
- The `DOCKER-USER` chain is empty.

**Impact.** The host has a global IPv6 address, so the SSH rule relies on the upstream routers to keep the internet out. Since 2026-10-13 SSH accepts keys only (finding 19), which limits what that exposure is worth to an attacker, but the rule should still be scoped. The stale and ineffective rules make the firewall harder to reason about.

**Fix.**

```bash
sudo ufw allow from 192.168.1.0/24 to any port 22 proto tcp
sudo ufw delete allow OpenSSH          # after confirming the LAN rule and Tailscale access work
sudo ufw status numbered               # then delete the stale and no-effect rules by number
```

Tailscale access to SSH is already covered by the `tailscale0` rule. To actually filter Docker-published ports, add rules to the `DOCKER-USER` chain or, better, stop publishing them (finding 6).

## 18. Data disk is past its rated load cycles

> **Partly fixed 2026-11-03.** Steps 2 and 3 are done: the disk's APM level is set to 254 at every boot, and the load cycle count stopped climbing (no change over 30 minutes, against about 24 an hour before). smartd now runs a short self-test daily and a long one weekly. Steps 1 and 4, an off-machine backup and a second disk, are still open. See the [changelog](../CHANGELOG.md#stopped-head-parking-on-the-data-disk-finding-18). The description below is kept as the record of what was wrong.

**Observed.** The 4 TB data disk passes SMART with no reallocated, pending, or uncorrectable sectors after 20,439 power-on hours. Its load cycle count is 485,123, and the normalised value for that attribute has reached its floor of 1. Desktop drives of this class are typically rated for about 300,000 cycles. The disk has been power-cycled only 44 times, so the count comes from the firmware parking the heads after a few seconds of idle, roughly 24 times an hour. No SMART self-test has ever been run on it.

**Impact.** This is the only copy of the application data, behind a writeback cache, and the photo library is not in any backup (finding 2). Head-parking wear does not predict failure on its own, but it removes margin on a single-disk tier.

**Fix.**

1. Get the data on this disk into a backup that lives somewhere else (finding 2).
2. Reduce parking. Try `sudo hdparm -B 254 /dev/sdb` and watch whether attribute 193 stops climbing; persist it in `/etc/hdparm.conf` if it does. Some firmware on this model ignores APM settings.
3. Schedule self-tests in `/etc/smartd.conf`, for example a short test daily and a long test weekly:

   ```
   DEVICESCAN -d removable -n standby -s (S/../.././02|L/../../6/03) -m root -M exec /usr/share/smartmontools/smartd-runner
   ```

4. Plan a replacement or a second disk to mirror onto, rather than waiting for a failure.

## 19. SSH password login was enabled by a drop-in

> **Fixed 2026-10-13.** See the [changelog](../CHANGELOG.md#disabled-ssh-password-login-finding-19).

**Observed.** `/etc/ssh/sshd_config` said `PasswordAuthentication no`, and this repo described SSH as key-only. The running daemon disagreed: `sshd -T` reported `passwordauthentication yes`, and the server offered `publickey,password` to clients. The cause was `/etc/ssh/sshd_config.d/50-cloud-init.conf`, left by the Ubuntu installer with `PasswordAuthentication yes`. `sshd_config` includes that directory on its first line, and sshd keeps the first value it reads for an option, so the drop-in won.

The log showed how long it had gone unnoticed: every login for the previous eight weeks had been by password, because the only authorised key belonged to no device in use.

**Impact.** Combined with a firewall rule allowing port 22 from anywhere (finding 17), the only things between the internet and a password prompt were the upstream routers and fail2ban.

**Fix.** Installed a key for the client actually in use, confirmed a key login in the server log, then set the drop-in to `PasswordAuthentication no` and reloaded sshd.

**Takeaway.** A setting in a config file is a statement of intent. `sshd -T` is the statement of fact. Check the effective configuration after every change, and check which authentication method the log says was used.

## 20. Host froze during the NVMe self-test

> **Partly fixed 2026-11-27.** The NVMe is now monitored but no longer self-tested, and the stale Windows Boot Manager entry is deleted. Still open: turning off CSM and setting the BIOS clock to UTC, which need hands-on access. A firmware update was looked into and deferred (step 4). See the [changelog](../CHANGELOG.md#stopped-self-testing-the-nvme-after-repeated-host-freezes-finding-20).

**Observed.** From 2026-11-04 the host froze hard four times, each time 1 to 2 minutes after `smartd` started its scheduled short self-test on all three disks. Nothing was logged at shutdown:

| Boot | Self-test started | Last journal line |
|---|---|---|
| 2026-11-04 | 02:29:38 | 02:30:39 |
| 2026-11-05 | 02:27:05 | 02:29:01 |
| 2026-11-06 | 20:23:16 (a missed test, run late) | 20:24:50 |
| 2026-11-26 | 02:27:36 | 02:28:46 |

The self-tests had been scheduled on 2026-11-03 (finding 18). The SATA disks' self-test logs show every short test completing. The Sabrent NVMe (Phison, firmware ECFM12.1) has no short test in its log at all, so none it started ever finished. It passes SMART with no media errors, but it shows 169 unsafe shutdowns and 2,608 error log entries.

Each freeze left the host off until someone power-cycled it (about 11 hours, 41 hours, 19 days and 40 hours). After these power cycles the board kept changing the boot order. The firmware still had a `Windows Boot Manager` entry, although no disk has a Windows install, plus legacy BBS entries for the two SATA disks, which means CSM is on. On 2026-11-27 the system clock also started exactly 5 hours fast (18,003 s), which matches the RTC being set to local time in the BIOS. chrony corrected it.

**Impact.** Unplanned outages of every service, each lasting until someone noticed. Backups after these boots ran before the databases were up and failed (seen on 2026-11-27).

**Fix.**

1. Monitor the NVMe without scheduling self-tests: an explicit `/dev/nvme0` line without `-s` above `DEVICESCAN` ([`smartd.conf`](../system/smartd.conf)). DEVICESCAN then skips it as a duplicate. *Done 2026-11-27.*
2. Delete the stale firmware boot entry: `efibootmgr -b 0000 -B`. *Done 2026-11-27.*
3. In the BIOS, turn off CSM so the legacy entries stop coming back, and set the clock to UTC. *Open (needs hands-on access).*
4. Check Sabrent for a newer firmware release for this drive. *Checked 2026-11-27; deferred.* The drive is the first Rocket revision (Phison E12, PCI `1987:5012`) on Phison's generic firmware. Forum reports describe a 12.2 and a 12.3. No release notes for either were found, and nothing says they fix hangs or self-test problems. LVFS (`fwupdmgr get-updates`) has no release for it. The update is a Windows tool or Sabrent's Control Panel, and it only works with the drive in the M.2 slot. This host has no Windows, so it would mean booting a Windows USB stick. Forum reports also disagree on whether the update wipes the drive, so imaging `/` first is required. Flashing from Linux with `nvme fw-download` would need the image pulled out of the Windows tool, which is too risky on the only boot drive. Revisit only if the host freezes again with self-tests off; at that point consider replacing the drive instead.

## 21. Cache SSD timeout took the data filesystem read-only

> **Partly fixed 2026-12-20.** The filesystem was recovered with no data loss and the cache now runs in writethrough mode. Still open: why the SSD stopped responding. See the [changelog](../CHANGELOG.md#recovered-the-data-filesystem-after-a-cache-ssd-timeout-and-fixed-the-unifi-backup-path-finding-21).

**Observed.** At 02:42 on 2026-12-20 the 112 GB Kingston A400 cache SSD (`sda`) stopped answering for about 35 seconds. A batch of reads and writes failed with `DID_TIME_OUT`. bcache was in writeback mode with dirty data on the SSD, so it logged "cache is dirty, stop it to avoid potential data corruption" and detached the cache. ext4 on `bcache0` aborted its journal and remounted itself read-only (`emergency_ro`). Immich's Postgres crash-looped on "Input/output error" and "Read-only file system". Every other service with data on `/mnt/storage` stayed up but could not write.

The SSD's SMART data shows no errors: no reallocated, uncorrectable or CRC counts, and an empty error log. It read at normal speed the same evening. Its scheduled short self-test started at 02:26 and completed without error before the timeout, so the self-test is not an obvious cause.

**Impact.** About 18.5 hours of degraded service for everything on `/mnt/storage`, and Immich was down entirely. In writeback mode, a permanent SSD failure at that moment would have lost the dirty data and left the HDD's filesystem inconsistent.

**Fix.**

1. Stop the containers that use `/mnt/storage` and unmount it. Re-register the SSD and then the HDD with bcache so the cache journal replays and the dirty data is still there. *Done 2026-12-20.*
2. Switch to `writethrough` so the SSD never holds the only copy of a write, and let the dirty data flush. *Done 2026-12-20.*
3. Only then run `e2fsck -f`. Running it before step 2 would have made the missing writes permanent. *Done 2026-12-20.*
4. Find out why the SSD hung, for example by checking for A400 firmware updates and watching for further timeouts. If it happens again, replace the SSD or drop the cache (`none`). *Open.*
