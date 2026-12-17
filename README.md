# Homelab on a TerraMaster NAS with Docker Compose

🇧🇷 [Versão em português](pt-br/README.md)

My home server setup: media (movies, TV, music), music discovery, listening stats and file sync, all from a **single Docker Compose file** and reachable from outside **without opening any router ports**, through Cloudflare Tunnel.

> This is a sanitized version. Domain, hostnames, tokens, usernames, passwords and IDs have been replaced with placeholders. Before using it, adapt paths, `PUID`/`PGID`, timezone and domain to your environment.

## Hardware

- **NAS**: TerraMaster F2-424 (Intel N95, 8 GB RAM), running TOS 7
- **SSD** for configuration (`appdata`) and music; **HDDs** for large media
- **Windows laptop** with a GPU on the local network, running the AudioMuse-AI worker (audio analysis is too heavy for the N95)

## What runs

| Area | Services |
|---|---|
| Downloads | Gluetun (ProtonVPN with port forwarding), qBittorrent, cross-seed |
| Media server | Plex (hardware transcoding via Quick Sync) |
| Media automation | Prowlarr, Sonarr, Radarr, Bazarr, Seerr, Agregarr (Trakt lists → Radarr/Sonarr) |
| Music | Navidrome, Octo-fiesta (Subsonic proxy with downloads), Digarr, Rewind (recap of Navidrome listens), AudioMuse-AI (+ Postgres and Redis) |
| Scrobbles | multi-scrobbler (hub) and Koito (stats and yearly recap) |
| Utilities | MeTube (yt-dlp web UI for one-off video and audio downloads) |
| Sync | Syncthing |
| Backup | Kopia (encrypted, with rclone replicas) |
| External access | cloudflared |

## Files

| File | Contents |
|---|---|
| [STACK.md](STACK.md) | Full documentation: architecture, network, each service, flows, operations, troubleshooting and backup |
| [docker-compose.yml](docker-compose.yml) | Active services |
| [docker-compose.inactive.yml](docker-compose.inactive.yml) | Disabled services and snippets, kept for reference |
| [env.example](env.example) | `.env` template (variable names only) |
| [digarr.env.example](digarr.env.example) | Template for Digarr's `env_file` |
| [koito/](koito/) | Koito + multi-scrobbler guide, multi-scrobbler configs and a script to fix ListenBrainz exports |
| [scripts/watch-gluetun.sh](scripts/watch-gluetun.sh) | Brings qBittorrent and cross-seed back when Gluetun restarts (cron every 30 min, see STACK.md 5.1) |

## Key decisions

- **One stack, one Docker network.** Containers find each other by name, and Cloudflare Tunnel points to `http://<container>:<internal-port>`, never to an IP. Moving to new hardware doesn't require touching the routes.
- **Cloudflare Access** with email OTP in front of every admin interface. Services used by client apps (Navidrome and Octo-fiesta, via the Subsonic API) stay outside Access, because those apps can't get through OTP; they rely on their own authentication. A Service Token is the alternative when the app can send custom headers.
- **Secrets outside the compose file**: `.env`, `digarr.env` and the multi-scrobbler `config.json`, which reads everything from the environment via `[[MS_*]]`.
- **Non-root user** (`PUID`/`PGID`) for every container that supports it.
- **Same `/data` path** in qBittorrent, the *arrs and cross-seed, so hardlinks work.
- **AudioMuse worker off the NAS**: Postgres and Redis are published only on the local network so the laptop worker can connect. Those ports never go through the tunnel.
- **Trakt lists as the request queue**: Agregarr turns Trakt lists (like the watchlist) into Plex collections and sends missing items straight to Radarr and Sonarr.
- **Centralized scrobbles**: Spotify and Navidrome send to multi-scrobbler, which forwards to Koito, ListenBrainz and Last.fm.

## Getting started

```sh
cp env.example .env                 # fill in the values
cp digarr.env.example digarr.env    # same (place it at the env_file path)
docker compose config --quiet       # validate; must not warn about empty variables
docker compose up -d
```

Then, in the Cloudflare dashboard (Zero Trust → Networks → Tunnels), create the `<service>.example.com → http://<container>:<port>` routes listed in [STACK.md](STACK.md#43-hostnames), replacing `example.com` with your domain, and the Access Applications with your own email policy.

The `/Volume1`, `/Volume2` and `/Volume3/ssd` paths are TOS volumes. On another system, replace them with yours.

## Disclaimer

Personal setup, shared as a reference. Use at your own risk and respect copyright law in your country.
