# Homelab

A single self-hosted server I built, hardened, and maintain as a hands-on project in systems administration, networking, and containers. This repo documents it the way I'd hand it off to another engineer: what runs, how it is wired together, why it is set up that way, and what currently needs fixing.

> **Snapshot:** this documentation started from a full audit of the live host on **2026-10-13**. Open issues from that audit are tracked in [`docs/findings.md`](docs/findings.md), and each fix is recorded in the [`CHANGELOG`](CHANGELOG.md) with its own commit.

## At a glance

| | |
|---|---|
| Host | `nath-serv`, Gigabyte B450 AORUS M, Ryzen 5 2600X (6c/12t), 32 GB RAM |
| OS | Ubuntu Server 26.04.1 LTS, kernel 7.0 |
| Storage | 238 GB NVMe (OS, Docker, backups) + 3.6 TB HDD cached by a 112 GB SATA SSD (bcache, writethrough) |
| Containers | Docker 29.9 with Compose v5: 10 Compose projects, 23 running containers |
| Also on the host | UniFi OS Server 5.1 (vendor-managed rootless Podman), Tailscale subnet router |
| Access | LAN and Tailscale, plus one app published with Tailscale Funnel; nothing is port-forwarded |
| Load | ~1% CPU and ~7 GB RAM at idle |

## Highlights

- **Reverse-proxied Docker stack.** Nginx Proxy Manager terminates TLS with a wildcard Let's Encrypt certificate (DNS-01 via DuckDNS). Application containers join a shared `proxy` network and are reached by container name instead of publishing ports.
- **Remote access without open ports.** The host is a Tailscale subnet router for the LAN. Split-horizon DNS makes the same hostnames resolve to the proxy on and off the LAN.
- **Tiered storage.** bcache puts a SATA SSD in front of a 4 TB HDD in writethrough mode, so bulk data lives on cheap disk with SSD-speed reads, and a cache failure cannot lose writes.
- **Thermal watchdog.** A bash service throttles, then pauses, the photo library's ML workload before the CPU reaches its shutdown limit.
- **Host hardening.** Key-only SSH for a single allowed user, root login disabled, UFW, fail2ban, unattended security updates.
- **Daily backups.** `pg_dump` plus restic on a systemd timer, with each source as an independent step so one failure cannot cancel the rest.

## Architecture

### Network and remote access

```mermaid
flowchart TB
    subgraph WAN[Internet]
        ISP[T-Mobile CGNAT]
        Remote[Remote client]
        TS((Tailscale<br/>coordination + relay))
    end

    subgraph Home[Home network]
        Old[Upstream router] --> Flint["GL.iNet Flint 2<br/>router + dnsmasq"]
        Flint --> Host["nath-serv<br/>Ubuntu Server"]
        Flint --> UniFi[UniFi network devices]
    end

    ISP --> Old
    Remote --> TS
    TS -- "WireGuard tunnel<br/>(subnet route to LAN)" --> Host
    Remote -. "Split DNS query<br/>for *.example.duckdns.org" .-> Flint
    UniFi -. "inform / STUN" .-> Host
```

### Host: services, storage, backups

```mermaid
flowchart TB
    Client[Client<br/>LAN or Tailscale] --> NPM["Nginx Proxy Manager<br/>TLS termination :443"]

    subgraph Docker["Docker"]
        direction TB
        NPM
        subgraph Proxy["proxy network (by container name)"]
            Immich
            Nextcloud[Nextcloud AIO]
            Vaultwarden
            CouchDB["CouchDB<br/>(Obsidian LiveSync)"]
            n8n
            Arcane
            ITTools[IT-Tools]
            SnapOtter
        end
    end

    subgraph Podman["Rootless Podman (uosserver user)"]
        UOS["UniFi OS Server<br/>Network app + bundled MongoDB"]
    end

    NPM --> Proxy
    NPM -- "via host IP" --> Bridge
    NPM -- "via host IP :11443" --> UOS
    NPM -- "via host IP :8123" --> HA["Home Assistant<br/>(host network)"]

    Proxy --> Storage[("/mnt/storage<br/>bcache: SATA SSD + 4 TB HDD")]
    Proxy -. "daily systemd timer" .-> Backups[("restic repo<br/>on NVMe")]

    Watchdog["Thermal watchdog<br/>(bash + systemd)"] -. "throttle / pause" .-> Immich
```

**Traffic flow:** clients reach services by hostname (`*.example.duckdns.org`). On the LAN, the router's dnsmasq answers those names with the host's LAN address. Off the LAN, Tailscale advertises the LAN subnet and uses Split DNS to send queries for that domain to the same router. Nginx Proxy Manager terminates TLS and forwards to the right backend.

More detail: [`docs/architecture.md`](docs/architecture.md)

## Services

| Service | Purpose | Runs as | Hostname |
|---|---|---|---|
| Nginx Proxy Manager 2.17 | Reverse proxy, wildcard TLS | Compose `homelab-core` | `npm.` |
| Arcane 3.1 | Container and Compose management UI | Compose `homelab-core` | `arcane.` |
| Immich 3.1 | Photo library with ML search | Compose `immich` | `immich.` |
| Nextcloud AIO (Nextcloud 34) | Files and documents | Compose `nextcloud` + AIO-managed containers | `cloud.` |
| Vaultwarden 1.37 | Password manager | Compose `vaultwarden` | `vault.` |
| Obsidian LiveSync (CouchDB 3.5) | Sync server for the Obsidian notes vault | Compose `obsidian-livesync` | `obsidian.` |
| n8n 3.5 | Workflow automation | Compose `n8n` | `n8n.` |
| IT-Tools | Developer utilities | Compose `utilities` | `it.` |
| SnapOtter 2.3 | File conversion, OCR, local AI tools | Compose `utilities` | `tools.` |
| Home Assistant 2026.11 | Home automation | Compose `homeassistant`, host network | `ha.` |
| UniFi OS Server 5.1 | UniFi network controller | Rootless Podman, systemd | `unifi.` |
| Tailscale 1.102 | Remote access, subnet router | Host package | – |

Full catalog with images, data paths, and update policy: [`docs/services.md`](docs/services.md)

## Documentation

| Document | Contents |
|---|---|
| [`docs/architecture.md`](docs/architecture.md) | How the pieces fit: request path, trust boundaries, design decisions |
| [`docs/host.md`](docs/host.md) | Hardware, OS, packages, systemd units and timers, users |
| [`docs/networking.md`](docs/networking.md) | LAN, DNS, Tailscale, Docker networks, listening ports, proxy hosts |
| [`docs/services.md`](docs/services.md) | Per-service reference |
| [`docs/storage-and-backups.md`](docs/storage-and-backups.md) | Disk layout, bcache, data locations, backup design and restore |
| [`docs/hardening.md`](docs/hardening.md) | SSH, firewall, fail2ban, updates, container exposure |
| [`docs/operations.md`](docs/operations.md) | Runbook: health checks, updates, restarts, recovery |
| [`docs/findings.md`](docs/findings.md) | Audit findings and recommended fixes, by priority, with status |
| [`CHANGELOG.md`](CHANGELOG.md) | Dated record of every change made to the server |

## Repository layout

```
compose/    Docker Compose files as deployed (secrets replaced by .env.example)
scripts/    Thermal watchdog, backup script, and their systemd units
system/     sysctl drop-ins, Tailscale GRO unit, wait-for-internet unit, Docker daemon and unit override, fail2ban, and sshd config
docs/       Architecture, host, networking, services, storage, hardening, operations, findings
```

## Design decisions

| Decision | Why | Where |
|---|---|---|
| Pin the `proxy` network subnet | An auto-assigned range changed after a daemon state reset and broke containers with static addresses ("address already in use") | [`compose/homelab-core`](compose/homelab-core/docker-compose.yml) |
| Tiered throttle/pause watchdog | An ML workload drove the CPU to its thermal shutdown limit | [`scripts/thermal-watchdog.sh`](scripts/thermal-watchdog.sh) |
| Split-horizon DNS | Double NAT and inherited WAN DNS broke name resolution after moving to Tailscale | [`docs/networking.md`](docs/networking.md#dns) |
| Let Docker wait briefly for public DNS, but never block it | `network-online.target` does not guarantee working DNS, so a small unit waits up to 120 s for a real lookup. It is a soft dependency, so a slow modem after a power cut delays Docker but cannot stop it starting | [`system/wait-for-internet.service`](system/wait-for-internet.service) |
| UniFi on UniFi OS Server, outside Docker | The controller used to run as a Docker container, where Layer 2 device discovery does not cross the bridge and adoption needed a manual `set-inform`. The vendor package publishes its ports on the host directly | [`docs/services.md`](docs/services.md#unifi-os-server) |

## Lessons learned

- Pin Docker network subnets explicitly; auto-assigned ranges can change after a daemon state reset and silently break anything with a static IP.
- Put static container addresses at the top of the subnet. Docker hands out the lowest free address, so a static address near the bottom will eventually be taken at boot.
- Set `default-address-pools` away from the LAN. Docker's built-in pools include `192.168.0.0/20`.
- Treat boot dependencies on the outside world as soft (`Wants=`, not `Requires=`). After a power cut the modem is often the last thing to come back.
- Failures can be masked by another layer. DNS problems only surfaced once a tool that had been intercepting DNS was replaced.
- Keep the stack small. Fewer services doing their jobs well beats a sprawl of half-maintained ones.
- Monitor before you need to. The thermal issue was caught only after a forced shutdown; the watchdog now handles it before that point.
- A backup job that fails silently is not a backup. Migrating one service broke the nightly job for every service for three weeks, and nothing alerted on it. Backup steps are now independent of each other.

## Notes

Domains, LAN addresses, usernames, and credentials in this repo are placeholders (`example.duckdns.org`, `192.168.1.0/24`, `admin`). Docker-internal subnets are real because they matter to the design. No real secrets are committed.
