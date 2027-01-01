# Hardening

What protects the host, how each control is configured, and where the limits are. Gaps found during the 2026-10-13 audit are in [findings](findings.md).

## Exposure model

- **One service is public.** The ISP uses CGNAT and no ports are forwarded. Since 2027-01-01 Tailscale Funnel publishes a single app, [Ours](services.md#ours), and nothing else. It relies on its own sign-in, which limits failed attempts per address.
- **Remote access to everything else is Tailscale only.** Membership of the tailnet is the perimeter. The host is a subnet router, so a tailnet device can reach the whole LAN.
- **Web services are reachable from the LAN and the tailnet** through Nginx Proxy Manager with TLS. Applications handle their own authentication; the proxy adds no access lists.

## SSH

Key-only. Effective settings, from `sudo sshd -T`:

```
permitrootlogin no
pubkeyauthentication yes
passwordauthentication no
kbdinteractiveauthentication no
allowusers admin
x11forwarding no
```

- Listens on port 22 on all interfaces; UFW decides who can connect.
- Each client device has its own key in the admin user's `authorized_keys`: the laptop and the phone. An older key from the host's first setup was removed on 2026-11-03.
- X11 forwarding is turned off by [`20-no-x11.conf`](../system/sshd_config.d/20-no-x11.conf).
- **Drop-ins win over `sshd_config`.** The main file starts with `Include /etc/ssh/sshd_config.d/*.conf`, and for most options sshd keeps the first value it reads. The Ubuntu installer leaves [`50-cloud-init.conf`](../system/sshd_config.d/50-cloud-init.conf) there, and until 2026-10-13 it contained `PasswordAuthentication yes`, which silently overrode the `no` in the main file ([finding 19](findings.md#19-ssh-password-login-was-enabled-by-a-drop-in)). cloud-init is disabled on this host, so the file will not be regenerated.
- Always check the effective values rather than the file contents:

```bash
sudo sshd -T | grep -Ei 'passwordauthentication|permitrootlogin|pubkeyauthentication|allowusers'
```

## Firewall (UFW)

| | |
|---|---|
| State | Enabled at boot, IPv6 enabled |
| Default inbound | DROP |
| Default outbound | ACCEPT |
| Default forward | ACCEPT (required for the Tailscale subnet router and Docker) |

Live rules on 2026-12-21 (`sudo ufw status verbose`), 15 in total:

| To | Action | From | Still meaningful? |
|---|---|---|---|
| 22/tcp | allow | anywhere, IPv4 and IPv6 | Yes. Broader than needed; see [finding 17](findings.md#17-firewall-rules-have-drifted) |
| any port on `tailscale0` | allow | anywhere, IPv4 and IPv6 | Yes. Admits all tailnet traffic |
| 8080/tcp | allow | LAN | Yes. UniFi device inform |
| 3478/udp | allow | LAN | Yes. UniFi STUN |
| 10001/udp | allow | LAN | Yes. UniFi discovery |
| 5514/udp | allow | LAN | Yes. Syslog from the UniFi devices, added 2026-12-21 |
| 11443/tcp | allow | `172.16.0.0/12` | Yes. Lets Nginx Proxy Manager reach the UniFi UI from the Docker network |
| 8123/tcp | allow | `172.16.0.0/12` | Yes. Lets Nginx Proxy Manager reach Home Assistant, which uses host networking |
| 443/tcp | allow | anywhere, IPv4 and IPv6 | No effect. The port is published by Docker |
| 80, 81, 8091 | allow | LAN | No effect. Published by Docker |

The `DOCKER-USER` chain is empty for both IPv4 and IPv6, so nothing restricts Docker-published ports beyond their bind address.

UniFi OS Server also listens on 8444, 8880 to 8882, 6789, 5671, 9543, 28082, and 10003/udp. None of those is allowed, so they are reachable only over Tailscale. That is fine unless the hotspot portal or mobile speed test features are wanted on the LAN.

### Docker and the firewall

Docker programs its own NAT and filter rules for published ports. Those rules are evaluated before UFW's, so **a UFW rule cannot restrict a port that Docker publishes**. The bind address in the Compose file is the control:

```yaml
ports:
  - "192.168.1.10:81:81"   # reachable only through the LAN address
  - "8097:80"              # reachable on every interface, IPv4 and IPv6
```

Every published port on this host uses the first form, except slskd's Soulseek peer port 50300, which is meant to be reachable by peers. Until 2026-11-03 three web backends used the second form; see [finding 6](findings.md#6-three-containers-publish-ports-on-every-interface). The preferred pattern is to publish nothing and let Nginx Proxy Manager reach the container over the `proxy` network.

Docker's IPv6 support is enabled (`ip6tables: true`), so the same reasoning applies to IPv6.

Ports forwarded for UniFi OS Server are ordinary host sockets opened by a user-space process, so UFW does filter those.

## fail2ban

[`jail.local`](../system/fail2ban-jail.local) enables the `sshd` jail:

| Setting | Value |
|---|---|
| `maxretry` | 5 |
| `findtime` | 10 minutes |
| `bantime` | 1 hour |
| Backend | systemd journal |
| Ban action | nftables |

The jail is active with no bans and one failed attempt on record, which is expected for a host with no internet-facing SSH.

## Updates

| Component | Mechanism |
|---|---|
| Ubuntu packages | `unattended-upgrades` daily, from the release, security, and ESM pockets |
| Third-party APT (Docker, Tailscale) | `unattended-upgrades` daily, since 2026-11-03 ([config](../system/52unattended-upgrades-thirdparty)) |
| Reboots | Not automatic. `/var/run/reboot-required` must be checked by hand |
| Tailscale | Its own auto-update |
| Containers | See [update policy](services.md#update-policy) |
| Firmware | `fwupd` refreshes metadata; updates are applied manually |

## Accounts and privilege

- One human account, in `sudo` (password required) and `docker`.
- Membership of the `docker` group is equivalent to root, because any member can start a privileged container or mount the host filesystem.
- A separate unprivileged `uosserver` account runs UniFi OS Server in rootless Podman.

## Containers

- **Docker socket mounts:** Arcane (read-write), Nextcloud AIO master (read-only), and the on-demand AIO watchtower. Each is a path to full control of the host.
- **Shared network:** everything on `proxy` can reach everything else on it, including the Immich database and cache. No inter-container filtering is applied.
- **Privileges:** no container runs with `--privileged` or host networking. No container has a memory or CPU limit, so one runaway workload can starve the rest; the thermal watchdog is the only brake.
- **Secrets:** Immich and Twingate values live in `.env` files inside a home directory with mode 750. See [finding 9](findings.md#9-credentials-written-inline) for the exceptions.
- **Image provenance:** images come from Docker Hub and GHCR by mutable tag. Since 2026-11-03 the stateful services are pinned to version tags and nothing updates images unattended.

## TLS

- One ECDSA wildcard certificate from Let's Encrypt, obtained by DNS-01 so no inbound HTTP is needed.
- Every proxy host forces HTTPS and sends an HSTS header (two-year max-age).
- Traffic between the proxy and backends is plain HTTP on the Docker bridge, except UniFi, which is HTTPS with the controller's self-signed certificate.

## Logging and detection

| Source | Where |
|---|---|
| System and services | journald, plus rsyslog files under `/var/log` |
| Performance history | `sysstat` (`sar`), 10-minute samples |
| Disk health | `smartd` to the journal |
| Thermal events | `journalctl -u thermal-watchdog` |
| Container logs | `docker logs`. json-file driver capped at 3 × 10 MB per container by [`daemon.json`](../system/docker-daemon.json) |

There is no alerting. Nothing notifies anyone when a unit fails, a disk reports errors, or a backup does not run. See [finding 3](findings.md#3-nothing-alerts-on-failure).
