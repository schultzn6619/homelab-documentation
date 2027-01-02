# Networking

Addresses on the LAN are placeholders (`192.168.1.0/24`, host at `192.168.1.10`). Docker subnets are real.

## Topology

```mermaid
flowchart LR
    Internet --- ISP[T-Mobile gateway<br/>CGNAT]
    ISP --- Flint["GL.iNet Flint 2<br/>192.168.1.1<br/>DHCP + dnsmasq"]
    Flint --- Host["nath-serv<br/>eno1 192.168.1.10"]
    Flint --- Devices[UniFi devices<br/>and LAN clients]
    Host -. tailscale0 .- Tailnet((Tailnet))
```

- The ISP gateway does carrier-grade NAT, so the home network has no public IPv4 address and cannot accept inbound connections. The Flint 2 sits behind it (double NAT).
- The host has one wired interface, `eno1`, configured by DHCP through netplan and systemd-networkd. The router has a static lease for it, which matters because Compose files and proxy hosts refer to the address literally.
- `eno1` also holds a global IPv6 address from the ISP prefix and a ULA address from the router.

## DNS

| Where | What resolves names |
|---|---|
| On the host | systemd-resolved stub, forwarding to the router (`192.168.1.1`) |
| LAN clients | Router dnsmasq, forwarding upstream to Cloudflare over DNS-over-HTTPS (via `dnsproxy`); rebind protection on, query logging off |
| Tailnet clients | Tailscale Split DNS sends `example.duckdns.org` to the router; everything else uses the client's normal DNS |

The service domain is a DuckDNS subdomain. Every hostname under it resolves to the host's LAN address, `192.168.1.10`. That works for remote clients too, because Tailscale routes the LAN subnet.

The router's local domain is `lan`. It must not be the tailnet's `ts.net` name: dnsmasq would then answer the server's Funnel name with its LAN address, and [Ours](services.md#ours) would fail on home Wi-Fi. A dnsmasq `server` entry also sends the Funnel name to the public resolver, so LAN clients use the same route as everyone else.

The host itself has `CorpDNS` disabled in Tailscale, so it never takes DNS settings from the tailnet.

Public DNS for the domain is only needed for the Let's Encrypt DNS-01 TXT challenge.

## Tailscale

| Setting | Value |
|---|---|
| Version | 1.102.4, auto-update enabled |
| Role | Subnet router, advertising `192.168.1.0/24` |
| Key expiry | Disabled for this node |
| Accept routes | No |
| Accept DNS | No |
| Tailscale SSH | Off |
| Exit node | Not offered, not used |
| Serve / Funnel | Funnel on 443, forwarding to `127.0.0.1:3080` ([Ours](services.md#ours)) only. Allowed by a `funnel` node attribute for the server's tag. Turn off with `sudo tailscale funnel reset` |
| Peers | 3 (a laptop, a phone, and the router) |

The router also runs Tailscale (since 2026-11-25), as an exit node and as a second subnet router for the same LAN subnet. Tailscale picks one of the two as primary and fails over to the other. Either path works: the router masquerades tailnet traffic into the LAN (fw3 rule `Tailnet-to-LAN-masquerade`), and its dnsmasq answers split-DNS queries from tailnet clients (`localservice=0`).

Supporting host configuration:

- [`system/99-tailscale.conf`](../system/99-tailscale.conf): IP forwarding.
- [`system/tailscale-gro.service`](../system/tailscale-gro.service): UDP GRO forwarding on `eno1`. Verified active: `rx-udp-gro-forwarding: on`, `rx-gro-list: off`.
- UFW was configured with `allow in on tailscale0`, so tailnet traffic is not filtered per port.

The earlier remote-access tool was Twingate. Its connector was removed from the `homelab-core` Compose file on 2026-11-04 ([finding 5](findings.md#5-homelab-core-compose-file-has-drifted-from-what-is-deployed)).

## Docker networks

| Network | Subnet | IPv6 | Used by |
|---|---|---|---|
| `proxy` | `172.18.0.0/16`, gateway `.1` | `fd00:dead:cafe::/64` | NPM and every proxied app. External network, created by `homelab-core` |
| `bridge` (default) | `172.17.0.0/16` | `fd00:dead:beef::/64` | No containers |
| `nextcloud-aio` | `172.19.0.0/16` | – | Nextcloud AIO child containers. Created by AIO |
| two unused networks | `172.20.0.0/24`, `172.22.0.0/16` | – | Left over from retired stacks; no containers attached |

Addresses on `proxy` at audit time. Only NPM's is static; the rest are assigned at start and can change.

| Container | Address |
|---|---|
| `npm` | `172.18.255.10` (static, at the top of the subnet so automatic assignment never reaches it) |
| `n8n` | `172.18.0.3` |
| `immich_postgres` | `172.18.0.4` |
| `immich_server` | `172.18.0.6` |
| `nextcloud-aio-mastercontainer` | `172.18.0.7` |
| `vaultwarden` | `172.18.0.8` |
| `immich_machine_learning` | `172.18.0.9` |
| `immich_redis` | `172.18.0.11` |
| `nextcloud-aio-apache` | `172.18.0.12` |

Note that `immich_postgres` and `immich_redis` are on the shared `proxy` network rather than a private one, because the Immich Compose file attaches every service to `proxy`.

## Reverse proxy hosts

All hosts listen on 80 and 443, force HTTPS, and use the same wildcard certificate (`*.example.duckdns.org`, ECDSA, Let's Encrypt, renewed by DNS-01; current certificate valid until 2027-01-09). None has an access list.

| Hostname | Backend | Scheme | Notes |
|---|---|---|---|
| `npm.` | `npm:81` | http | NPM admin UI |
| `arcane.` | `arcane:3552` | http | Arcane. Websockets on |
| `immich.` | `immich_server:2283` | http | |
| `cloud.` | `nextcloud-aio-apache:11000` | http | |
| `vault.` | `vaultwarden:80` | http | |
| `notes.` | `trilium:8080` | http | Trilium was removed on 2026-10-25, so this returns 502. Delete the host in the NPM UI |
| `obsidian.` | `couchdb:5984` | http | Obsidian LiveSync. Advanced config: `proxy_buffering off`, `client_max_body_size 50M`, long read timeout |
| `n8n.` | `n8n:5678` | http | |
| `it.` | `it-tools:80` | http | |
| `tools.` | `snapotter:1349` | http | SnapOtter, by its network alias |
| `music.` | `navidrome:4533` | http | Navidrome |
| `slskd.` | `slskd:5030` | http | slskd web UI, websockets on |
| `unifi.` | `192.168.1.10:11443` | https | UniFi OS Server; "block common exploits" is off for this host |
| `ours.` | `ours:3000` | http | Ours. Advanced config: `client_max_body_size 40m`. Also public through Funnel, which bypasses this proxy |
| `ha.` | `192.168.1.10:8123` | http | Home Assistant (host network). Websockets on |

## Listening ports on the host

### Host processes

| Port | Bind | Process | Purpose |
|---|---|---|---|
| 22/tcp | all | `sshd` | SSH |
| 53 | loopback | `systemd-resolved` | Stub resolver |
| 323/udp | loopback | `chronyd` | Control socket |
| 41641/udp | all | `tailscaled` | WireGuard |
| 10001/udp | all | `discovery` (UniFi OS Server, runs on the host as `uosserver`) | UniFi device discovery |
| 11002/tcp | loopback | `discovery` | Local control port |
| 8123/tcp | all | `homeassistant` container, host network | Home Assistant. UFW admits it only from the Docker networks (NPM) and Tailscale |
| high tcp port | Tailscale address | `tailscaled` | PeerAPI |

### Docker-published ports

| Port | Bind | Container | Purpose |
|---|---|---|---|
| 80, 443/tcp | LAN address | `npm` | Reverse proxy |
| 81/tcp | LAN address | `npm` | NPM admin UI (direct) |
| 8091/tcp | LAN address | `nextcloud-aio-mastercontainer` | AIO admin interface (container port 8080, self-signed HTTPS) |
| 50300/tcp | all, IPv4 and IPv6 | `slskd` | Soulseek peer connections. Not forwarded on the router |
| 5030/tcp | loopback | `slskd` | slskd API for the Discover Weekly job |

### UniFi OS Server (rootless Podman, forwarded by `pasta`)

| Port | Bind | Purpose |
|---|---|---|
| 11443/tcp | all | Web UI (container port 443); proxied as `unifi.` |
| 8080/tcp | all | Device inform |
| 8444/tcp | all | Hotspot portal HTTPS |
| 8880 to 8882/tcp | all | Hotspot portal redirect |
| 6789/tcp | all | Mobile speed test |
| 5671/tcp | all | AMQPS |
| 9543/tcp | all | Identity hub |
| 28082/tcp | all | Published by the Network application; purpose not documented by the vendor |
| 3478/udp | all | STUN |
| 5514/udp | all | Remote syslog |
| 10003/udp | all | Device discovery |
| 11084/tcp | loopback | UniFi Core |

Because these are forwarded by a user-space process, UFW applies to them like any other host socket.

## Boot ordering

`systemd-networkd-wait-online` waits for `eno1` only (netplan's generated override) and finishes within a second. Until October 2026 it timed out at boot, and two units were added to compensate. They are kept, because `network-online.target` still does not guarantee working DNS:

1. `tailscale-gro.service` runs after `network-online.target` and before `tailscaled`.
2. `wait-for-internet.service` runs before `docker.service` and loops until `getent hosts` can resolve a public name, for up to 120 seconds. Docker only `Wants=` it ([override](../system/docker-override.conf)), so if the uplink is still down after a power cut Docker starts anyway when the wait times out. Until 2026-11-04 it was `Requires=`, which would have left Docker stopped.
3. `net.ipv4.ip_nonlocal_bind` and `net.ipv6.ip_nonlocal_bind` are set ([`60-nonlocal-bind.conf`](../system/60-nonlocal-bind.conf)), so containers that publish ports on the LAN address can start even if DHCP has not assigned it yet.

Docker creates new networks from `10.88.0.0/16` in `/24` blocks (`default-address-pools` in [`daemon.json`](../system/docker-daemon.json)). Docker's built-in pools include `192.168.0.0/20`, which contains the LAN, so a new Compose network could otherwise have cut the host off the LAN. Existing networks keep their subnets.
