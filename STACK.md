# TerraMaster F2-424 homelab: stack documentation

Public, sanitized version of my homelab documentation. Domain, tokens, usernames and other secrets have been replaced with placeholders (see README.md).

Files that go with this document, in the same folder:

| File | Goes to | Contents |
|---|---|---|
| [docker-compose.yml](docker-compose.yml) | `/Volume3/ssd/docker-compose.yml` | The 20 active services only |
| [docker-compose.inactive.yml](docker-compose.inactive.yml) | Keep alongside, not used day to day | Disabled services and snippets |
| [env.example](env.example) | Template for `/Volume3/ssd/.env` | Names of every variable, no values |
| [digarr.env.example](digarr.env.example) | Template for `/Volume3/ssd/appdata/digarr/digarr.env` | Digarr variables |
| [koito/config-centralized.json](koito/config-centralized.json) | `/Volume3/ssd/appdata/multi-scrobbler/config.json` | multi-scrobbler sources and clients |

---

## Contents

1. [Overview](#1-overview)
2. [Hardware and storage](#2-hardware-and-storage)
3. [Critical files and secrets](#3-critical-files-and-secrets)
4. [Network and external access](#4-network-and-external-access)
5. [Active services](#5-active-services)
6. [Flows](#6-flows)
7. [Day-to-day operations](#7-day-to-day-operations)
8. [Troubleshooting](#8-troubleshooting)
9. [Backup, recovery and plan B](#9-backup-recovery-and-plan-b)
10. [Inactive services](#10-inactive-services)
11. [Possible improvements](#11-possible-improvements)
12. [Changelog](#12-changelog)

---

## 1. Overview

A TerraMaster NAS runs everything from a **single Docker Compose file** (`/Volume3/ssd/docker-compose.yml`). External access goes only through **Cloudflare Tunnel**: no router ports are opened.

```
                         Internet
                            │
                 Cloudflare (Tunnel + Access)
                            │
                      cloudflared ── Docker network (container names)
                            │
 ┌──────────────────────────┼─────────────────────────────────────────┐
 │ Downloads      gluetun (ProtonVPN) ─┬─ qbittorrent                  │
 │                                      └─ cross-seed                   │
 │ Automation     prowlarr · sonarr · radarr · bazarr · seerr ·         │
 │                agregarr                                             │
 │ Music          navidrome · octo-fiesta · digarr · rewind ·          │
 │                audiomuse (+ postgres + redis)                       │
 │ Scrobbles      multi-scrobbler · koito                              │
 │ Utilities      metube (yt-dlp, one-off downloads)                   │
 │ Media          plex (network_mode: host, Quick Sync via /dev/dri)    │
 │ Sync           syncthing                                            │
 │ Backup         kopia (repository on HDD → cloud + LAN computer)     │
 └─────────────────────────────────────────────────────────────────────┘

 Outside compose:  AudioMuse worker (Windows laptop, local network)
```

**Guiding principles**

- **One stack.** Everything in the same compose file and the same Docker network, so containers find each other by name.
- **Tunnel by container name**, never by IP: Cloudflare points to `navidrome:4533`, not `192.168.x.x:4533`. Moving to new hardware doesn't require touching the routes.
- **Secrets outside the compose file**: in `.env`, `digarr.env`, and read by the multi-scrobbler `config.json` via `[[MS_*]]`.
- **A non-root user** (`PUID`/`PGID`, set in `.env`) for everything that supports it. Use the UID/GID of your user on the NAS (`id <user>`).
- **Admin interfaces behind Cloudflare Access (email OTP).** The exceptions are Navidrome and Octo-fiesta, used by client apps, which rely on their own authentication only (see section 4).
- **Data on the SSD** (`/Volume3/ssd/appdata`); large media on the HDDs.

---

## 2. Hardware and storage

| Item | Detail |
|---|---|
| NAS | TerraMaster F2-424 |
| CPU | Intel N95 |
| RAM | 8 GB |
| OS | TOS 7 |
| Helper laptop | Windows laptop (32 GB RAM, GPU) running the AudioMuse worker, with its own compose file |

### Volumes

| Path | Disk | Contents |
|---|---|---|
| `/Volume3/ssd` | SSD | Compose, `.env`, appdata, music, Obsidian |
| `/Volume3/ssd/appdata/<service>` | SSD | Configuration and persistent data for each container |
| `/Volume3/ssd/music` | SSD | Main music library (~30k tracks) |
| `/Volume3/ssd/musicoctofiesta` | SSD | Octo-fiesta downloads, pending curation |
| `/Volume3/ssd/obsidian` | SSD | Obsidian vault (synced by Syncthing) |
| `/Volume2/data` | HDD | Downloads and main media: `movies`, `tv`, `anime`, `comics`, `mangas`, `books` |
| `/Volume1/Media` | Smaller HDD | `tv-manual`, `movies-manual`, `anime` (outside automation) |

`/Volume2/data` is mounted as `/data` in qBittorrent, Sonarr, Radarr, Bazarr and cross-seed. Using the same path everywhere enables hardlinks and instant moves.

---

## 3. Critical files and secrets

| File | Purpose |
|---|---|
| `/Volume3/ssd/docker-compose.yml` | The whole stack |
| `/Volume3/ssd/.env` | `${...}` variables for the compose file. Template: [env.example](env.example) |
| `/Volume3/ssd/appdata/digarr/digarr.env` | Digarr `env_file`, including `DIGARR_ENCRYPTION_KEY` |
| `/Volume3/ssd/appdata/multi-scrobbler/config.json` | Scrobble sources and clients (no secrets inside; `chmod 600`, owned by `PUID`) |
| `/Volume3/ssd/appdata/cross-seed/config.js` | qBittorrent password and Prowlarr Torznab URLs |

**Where the real values live:** in a password manager (Last.fm keys, Prowlarr API key, etc.). This document only names variables.

**`.env` gotchas**

- Format is `NAME=value`, no spaces around `=`, no quotes and no comment on the same line. Stray spaces once made Compose read variables as empty.
- To check without exposing values: `awk -F= '/^[A-Z_]+=/{print $1, length($2)}' /Volume3/ssd/.env`
- Editing with Notepad over a Windows share can save it as `.env.txt` or with Windows line endings (`sed -i 's/\r$//' .env` fixes it).

**Important reminder:** if you change the qBittorrent password, update it in **Radarr, Sonarr, Prowlarr, cross-seed (`config.js`) and any remote torrent app on your phone** too.

---

## 4. Network and external access

### 4.1 Cloudflare Tunnel

- Own domain (here `example.com`, a placeholder) with DNS on Cloudflare.
- The `cloudflared` container runs with `TUNNEL_TOKEN` from `.env`.
- Routes live in: **Zero Trust → Networks → Connectors → (tunnel) → Published Application Routes**.
- **Rule:** each route's Service is `http://<container-name>:<internal-port>`, not the port published on the host. Example: Digarr is `http://digarr:3000`, not `:3001`.
- **qBittorrent is a naming exception:** it uses Gluetun's network, so the route is `http://gluetun:8080`. In the qBittorrent WebUI, under **Settings → WebUI → Server domains**, `torrent.example.com` must be listed, or the tunnel returns 401.

### 4.2 Cloudflare Access

| Type | Used on | How it works |
|---|---|---|
| **Email OTP** | Every admin interface opened in a browser | Code sent to the email address(es) allowed by the policy; session valid for 30 days |
| **Email OTP, its own Application** | MeTube | Separate policy with your email **and anyone else who will use it** (e.g. a friend). Separate on purpose: adding someone else's email to the policy of the shared Applications would give them access to all of those hostnames |
| **No Access** | Octo-fiesta | Tunnel HTTPS + Subsonic authentication only. Same reason as Navidrome: client apps can't get through OTP |
| **No Access** | Navidrome | Tunnel HTTPS + Navidrome username and password only. A Service Token was tried (*Service Auth* policy, `CF-Access-Client-Id` and `CF-Access-Client-Secret` headers), but one of the client apps (Symfonium or Feishin) couldn't send the headers |

On the free plan, each Application protects up to 5 hostnames. That's why there are several Applications, all with the same email policy.

**Rule of thumb:** browser-based admin interfaces go behind Access OTP. Services consumed by client apps (Subsonic, desktop apps, WebDAV, etc.) can't do OTP: use a Service Token if the app can send custom headers, or rely on native authentication. Test the client before locking it down.

### 4.3 Hostnames

| Hostname | Route (Service) | Protection |
|---|---|---|
| `jelly.example.com` | `http://seerr:5055` | Access OTP (App 1) |
| `radarr.example.com` | `http://radarr:7878` | Access OTP (App 1) |
| `sonarr.example.com` | `http://sonarr:8989` | Access OTP (App 1) |
| `prowlarr.example.com` | `http://prowlarr:9696` | Access OTP (App 1) |
| `torrent.example.com` | `http://gluetun:8080` | Access OTP (App 1) |
| `agregarr.example.com` | `http://agregarr:7171` | Access OTP (App 2) |
| `bazarr.example.com` | `http://bazarr:6767` | Access OTP (App 2) |
| `syncthing.example.com` | `http://syncthing:8384` | Access OTP (App 2) |
| `stirling.example.com` | `http://stirling-pdf:8080` | Service **inactive**; desktop app doesn't work with OTP |
| `octofiesta.example.com` | `http://octo-fiesta:8080` | No Access (Subsonic auth only) |
| `scrobbler.example.com` | `http://multi-scrobbler:9078` | Access OTP |
| `navidrome.example.com` | `http://navidrome:4533` | No Access (Navidrome auth only) |
| `digarr.example.com` | `http://digarr:3000` | Access OTP |
| `koito.example.com` | `http://koito:4110` | Access OTP |
| `audiomuse.example.com` | `http://audiomuse:8000` | Access OTP |
| `metube.example.com` | `http://metube:8081` | Access OTP (its own Application, including a friend's email) |
| `rewind.example.com` | `http://rewind:4000` | Access OTP + Navidrome login |

### 4.4 Host ports (local network)

| Host port | Service | Internal port | Notes |
|---|---|---|---|
| 2468 | cross-seed | 2468 | Published by gluetun |
| 3001 | digarr | 3000 | |
| 4110 | koito | 4110 | |
| 4533 | navidrome | 4533 | |
| 5055 | seerr | 5055 | |
| 5274 | octo-fiesta | 8080 | |
| 5432 | audiomuse-postgres | 5432 | Used by the laptop worker |
| 6380 | audiomuse-redis | 6379 | 6379 was already taken; used by the laptop worker |
| 6767 | bazarr | 6767 | |
| 7171 | agregarr | 7171 | |
| 7878 | radarr | 7878 | |
| 8000 | audiomuse | 8000 | |
| 8080 | qbittorrent | 8080 | Published by gluetun |
| 8082 | metube | 8081 | Host port 8081 stays reserved for Stirling |
| 8384 | syncthing | 8384 | Web UI |
| 8990 | sonarr | 8989 | 8989 is used by TOS 7 |
| 9078 | multi-scrobbler | 9078 | |
| 9696 | prowlarr | 9696 | |
| 42000 | rewind | 4000 | Runs as root (see 5.3) |
| 51515 | kopia | 51515 | Web UI; local network only, no tunnel route |
| 32400 (+ Plex discovery ports) | plex | same | `network_mode: host`, no mapping |
| 22000 tcp/udp, 21027 udp | syncthing | same | Sync and discovery |

Ports reserved for inactive or planned services: 8081 (Stirling), 8180 (YACReader), 8282 (Tautulli).

---

## 5. Active services

### Summary

| Service | Role | Image |
|---|---|---|
| gluetun | ProtonVPN with port forwarding | `qmcgaw/gluetun` |
| qbittorrent | Torrent client | `lscr.io/linuxserver/qbittorrent` |
| cross-seed | Automatic cross-seeding | `ghcr.io/cross-seed/cross-seed:6` |
| prowlarr | Indexers | `lscr.io/linuxserver/prowlarr` |
| sonarr | TV shows | `lscr.io/linuxserver/sonarr` |
| radarr | Movies | `lscr.io/linuxserver/radarr` |
| bazarr | Subtitles | `lscr.io/linuxserver/bazarr` |
| seerr | Media requests (successor to Jellyseerr) | `ghcr.io/seerr-team/seerr` |
| agregarr | Plex collections/lists; downloads missing items from Trakt lists via Radarr/Sonarr | `bitr8/agregarr` |
| navidrome | Music server (Subsonic) | `deluan/navidrome` |
| octo-fiesta | Subsonic proxy with Qobuz downloads | `ghcr.io/v1ck3s/octo-fiesta` |
| digarr | Music discovery (Last.fm) | `docker.io/iuliandita/digarr` |
| rewind | Wrapped-style recap of Navidrome listens | `bernardogiordano/rewind` |
| audiomuse | Sonic analysis (web UI) | `ghcr.io/neptunehub/audiomuse-ai` |
| audiomuse-postgres | AudioMuse database | `postgres:15-alpine` |
| audiomuse-redis | AudioMuse queue | `redis:7-alpine` |
| koito | Listening stats | `gabehf/koito` |
| multi-scrobbler | Scrobble hub | `foxxmd/multi-scrobbler` |
| metube | One-off video/audio downloads (yt-dlp) | `ghcr.io/alexta69/metube` |
| plex | Media server (movies and TV), hardware transcoding | `lscr.io/linuxserver/plex` |
| kopia | Encrypted, versioned backup of appdata and Obsidian | `kopia/kopia` |
| syncthing | File sync | `lscr.io/linuxserver/syncthing` |
| cloudflared | Cloudflare Tunnel | `cloudflare/cloudflared` |

### 5.1 Downloads

**Gluetun**
- ProtonVPN over OpenVPN, `VPN_PORT_FORWARDING=on`, server country from `VPN_SERVER_COUNTRIES`.
- The `VPN_PORT_FORWARDING_UP/DOWN_COMMAND` hooks push the forwarded port to qBittorrent through its API, automatically.
- Variables: `OPENVPN_USER`, `OPENVPN_PASSWORD` (OpenVPN credentials from the ProtonVPN dashboard, not the account login).
- Data: `appdata/gluetun`.

**qBittorrent**
- `network_mode: service:gluetun`: all traffic goes through the VPN. If Gluetun goes down, qBittorrent has no network (intended).
- **Comes back on its own after a Gluetun drop.** With `network_mode: service:gluetun`, when Gluetun restarts (internet outage, router reboot), qBittorrent and cross-seed get stuck in the old network or stop with `Exited (255)`, and `restart: unless-stopped` does not bring them back. Two pieces fix it:
  - `depends_on: gluetun: {condition: service_healthy, restart: true}` on both: when *compose* restarts or recreates Gluetun (updates, `up -d`), they wait for Gluetun to be healthy and are restarted along with it. Needs Compose 2.17 or newer.
  - `scripts/watch-gluetun.sh` in cron every 30 min (`/etc/cron.d/watch-gluetun`, run as a user with Docker access): if Gluetun is *healthy* and either one is stopped or on a network other than the current Gluetun's, it recreates just that one with `docker compose up -d --no-deps --force-recreate`. It also checks that qBittorrent's listen port is the current forwarded port (`/tmp/gluetun/forwarded_port`) and fixes it through the API, since Gluetun only notifies qBittorrent when the VPN connects. It does nothing while Gluetun is unhealthy and only logs (`logs/watch-gluetun.log`) when it acts. Diagnosis without changes: `sh scripts/watch-gluetun.sh --test`.

```sh
cat > /etc/cron.d/watch-gluetun <<'CRON'
SHELL=/bin/sh
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/30 * * * * root sh /Volume3/ssd/scripts/watch-gluetun.sh
CRON
chmod 644 /etc/cron.d/watch-gluetun
```
- Volumes: `/data` (Volume2), `/comics`, and the three Volume1 folders, outside automation.
- On first run, the temporary password shows up in `docker logs qbittorrent`. Under **Tools → Options → WebUI**, change the username and password and tick *bypass authentication for clients on localhost*.

**cross-seed**
- Also on Gluetun's network; talks to qBittorrent at `localhost:8080` and to Prowlarr at `prowlarr:9696`.
- Configured in `appdata/cross-seed/config.js`. Key settings:
  - `action: "inject"`, `matchMode: "flexible"`, `linkDirs: ["/data"]`, `linkCategory: "cross-seed"`, `duplicateCategories: false`.
  - `blockList` skips the `movies-manual` and `tv-manual` categories.
  - `rssCadence: 30` min, `searchCadence: 1440` min, `searchLimit: 400`, `delay: 30` s.
  - `torrentClients`: `qbittorrent:http://<user>:<password>@localhost:8080`.
  - `torznab`: one URL per Prowlarr indexer, `http://prowlarr:9696/<id>/api?apikey=<key>` (same key for all).
- **When you add an indexer to Prowlarr:** add its Torznab URL to `config.js` and restart cross-seed.

### 5.2 Indexers and automation

- **Prowlarr**: indexers, synced to Sonarr and Radarr (Settings → Apps, with each one's API key). Download client: qBittorrent at `gluetun:8080`.
- **Sonarr / Radarr**: root folders inside `/data`. Download client: qBittorrent. Discord notifications: **Settings → Connect → Discord**, with the channel's Webhook URL (Discord → channel → Integrations → Webhooks), triggers *On Download* and *On Upgrade*.
- **Bazarr**: subtitles for everything in `/data`.
- **Seerr** (formerly Jellyseerr): movie and TV requests, forwarded to Sonarr/Radarr. Rarely used since Trakt lists started going through Agregarr. Published as `jelly.example.com`. Since Dec 9, 2026 it uses the official `ghcr.io/seerr-team/seerr` image (Jellyseerr was deprecated and became Seerr; data is migrated automatically on first start).
  - Unlike the other services, it runs as the image's `node` user (UID 1000), with no `PUID`/`PGID`: `appdata/seerr` must be owned by `1000:1000`. The compose block needs `init: true`.
- **Agregarr**: uses the `bitr8/agregarr` fork (the original stopped getting updates). Drop-in, same volumes. Repository: https://github.com/bitr8/agregarr-dev.
  - **Trakt lists → downloads:** Agregarr reads Trakt lists (for example, the watchlist) and builds Plex collections from them. With the download-missing-items option enabled on a collection, anything not yet in the library goes **straight to Radarr (movies) and Sonarr (TV)**. So adding something is just a matter of putting it on a Trakt list.
  - Sync interval is set per list: the default for lists that change often (like the watchlist) and a much longer period for stable lists.
  - Because of this integration, Seerr is rarely used and partly redundant.

References: [Servarr Wiki](https://wiki.servarr.com/), [TRaSH Guides](https://trash-guides.info/).

### 5.3 Music

**Navidrome**
- Libraries (Settings → Libraries): `/music` (main) and `/musicoctofiesta` (curation). Both mounted read-only. `/musicoctofiesta` must be a separate mount, not inside `/music`.
- `ND_AGENTS: audiomuseai,lastfm,deezer`: the AudioMuse plugin provides similar tracks, mixes and radio. `ND_PLUGINS_ENABLED` and `ND_PLUGINS_AUTORELOAD` must be on.
- Last.fm: the key (`ND_LASTFM_APIKEY`/`SECRET`, a "Navidrome" app on Last.fm) stays in the compose file for artist bios and images. **Last.fm scrobbling is turned off in the UI** (Personal), because multi-scrobbler does the scrobbling.
- `ND_LISTENBRAINZ_BASEURL` points to multi-scrobbler. In the UI, **Personal → ListenBrainz** is on, with the token set to `MS_NAVIDROME_TOKEN`, not the real ListenBrainz token.
- Clients: Symfonium (Android) and Feishin. Published without Cloudflare Access: the only external protection is the Navidrome login, so use a strong password and don't reuse the admin password elsewhere.
- Artist images from Spotify (optional, not configured): `ND_SPOTIFY_ID`/`ND_SPOTIFY_SECRET`, from an app at developer.spotify.com.

**Octo-fiesta**
- Subsonic proxy in front of Navidrome: searches Qobuz for what's not in the library and downloads it to `/Volume3/ssd/musicoctofiesta`.
- Connects to Navidrome at `http://navidrome:4533` with an admin user (`SUBSONIC_ADMIN_*`).
- Qobuz at MP3 320, `STORAGE_MODE=Permanent`, folders `{artist}/{year} - {album}/{disc}_{track} - {title}`.
- Clients (NaviBeat on Android and Windows) point to `https://octofiesta.example.com` with the Subsonic credentials, not to Navidrome directly.
- Qobuz is used **only as a download source**: listening happens in Navidrome, and scrobbles already go through multi-scrobbler.
- Deezer is disabled (see section 10).

**Digarr**
- Music discovery built on Last.fm, with an embedded PGlite database (`DATABASE_URL` and `DB_HOST` intentionally empty).
- Hardened container: `read_only`, `cap_drop: ALL`, `no-new-privileges`, limited to 768 MB and 2 CPUs.
- `digarr.env`: `DIGARR_ENCRYPTION_KEY` (generate with `openssl rand -hex 32`; **without it, encrypted data is lost**), `DIGARR_INITIAL_USERNAME`, `DIGARR_INITIAL_PASSWORD`, `LASTFM_USERNAME`, `LASTFM_API_KEY`, `ALLOWED_ORIGIN`, `DIGARR_ALLOW_INSECURE_COOKIES`.
- Published at `https://digarr.example.com`. With the tunnel, `digarr.env` must have `ALLOWED_ORIGIN=https://digarr.example.com` and `DIGARR_ALLOW_INSECURE_COOKIES=false`, no duplicate lines and no trailing slash. The origin must match exactly the URL opened in the browser: with it on https, logging in via the local IP (`:3001`) stops working.

**Rewind**
- "Spotify Wrapped"-style recap (per year or all time): top songs, artists, albums and genres, listening clock, streaks, song of the month. Each card exports as an image and each slide plays a song from the library.
- Reads `navidrome.db` directly, mounted **read-only** (`appdata/navidrome:/data:ro`). It only sees what was played in Navidrome (native scrobbling, Navidrome ≥ 0.59); Spotify listens are left out. For the full picture, use Koito's recap.
- Cover art and audio go through Rewind itself, which forwards to `NAVIDROME_URL=http://navidrome:4533` (internal network). No database of its own: nothing to add to the backup.
- Multi-user mode (no `NAVIDROME_USER`/`NAVIDROME_API_KEY`): log in with the Navidrome username and password. The session lives in a cookie encrypted with `REWIND_SESSION_SECRET`; changing it logs everyone out.
- **Runs as root** (exception to PUID/PGID): the image ships `/app/dist/web` as root-owned mode 700 and, with another user, answers "Cannot GET /". Offset with `read_only: true` and `no-new-privileges`.
- Published at `https://rewind.example.com` behind Access OTP. LAN: port 42000.
- If it shows up empty or broken after a Navidrome update (v0.64 changed internal IDs), log out and back in.

**AudioMuse-AI**
- Acoustic analysis of the library: Similar Songs, Instant Mix, radio, Music Map, Song Paths, semantic search.
- The NAS runs `audiomuse` (flask web UI, port 8000), `audiomuse-postgres` (analyses and indexes) and `audiomuse-redis` (queue). Data in `appdata/audiomuse/{postgres,redis,temp}`, on the SSD.
- **The worker runs on the Windows laptop.** On the NAS it analyzed ~30 tracks/hour and made the system unstable. The laptop worker connects to `NAS_IP:5432` (Postgres) and `NAS_IP:6380` (Redis), which is why those ports are published on the local network. Don't expose them through the tunnel. The laptop has to be on for analysis to progress.
- Navidrome integration set up through the Setup Wizard (Navidrome URL, username and password). Lyrics analysis turned off initially.
- More workers can be added on other machines on the network, pointing to the same Postgres and Redis.

### 5.4 Scrobbles

**multi-scrobbler (MS)**
- Single scrobble hub. Sources: `spotify` (dev app, polling, `scrobbleBacklog: true`) and `navidrome` (type `endpointlz`, receives through the ListenBrainz-compatible API). Clients: `koito`, `listenbrainz` and `lastfm`.
- Dashboard at `https://scrobbler.example.com`. With `BASE_URL` on https, login only works through the hostname, not the IP. To re-authorize Spotify or Last.fm, use the **padlock icon** on the card.
- `config.json` in `appdata/multi-scrobbler/` (a copy of `koito/config-centralized.json`). It's only read at startup: after editing, `docker compose up -d --force-recreate multi-scrobbler`. Every entry needs `configureAs`.
- Inside the container, every variable uses the `MS_` prefix. Names like `KOITO_*`, `SPOTIFY_*` or `LASTFM_*` make MS try to build components "from ENV" and fail.
- A scrobble happens at half the track or 4 minutes; pausing and resuming doesn't create a duplicate.
- Spotify app: the owner must have a Premium account (a Spotify requirement since March 2026). Redirect URI: `https://scrobbler.example.com/callback`.

**Koito**
- Listening stats and yearly recap. Receives everything only through MS.
- v0.3.x with embedded SQLite: **do not set `KOITO_DATABASE_URL`**.
- `KOITO_FORCE_TZ=${TZ}`, `KOITO_LOGIN_GATE=true`. The API key (Settings → API Keys) goes into `KOITO_API_KEY` in `.env`.
- History import: drop the `.zip` into `appdata/koito/import/` and restart; Koito moves the file to `import_complete/`. Limit the range with `KOITO_IMPORT_AFTER_UNIX`/`KOITO_IMPORT_BEFORE_UNIX` and go easy on the N95 with `KOITO_THROTTLE_IMPORTS_MS=50`. **Don't restart Koito during an import.**
- If a `latest` update breaks something, pin the tag (e.g. `gabehf/koito:v0.3.2`).
- Detailed setup guide: [koito/koito-guide.md](koito/koito-guide.md).

### 5.5 Sync and access

**Syncthing**
- Folders: `/obsidian`, `/music`, `/books`, `/musicoctofiesta`. Web UI on 8384, published as `syncthing.example.com`.

**cloudflared**
- See section 4.

**Kopia**
- Daily backup of appdata and Obsidian. Details in section 9.1.

### 5.6 Plex

`plex` container since Dec 11, 2026 (previously the native TOS app, which stopped coming back on its own after outages following a system update).
- `network_mode: host`: still at `NAS_IP:32400`. Agregarr and Seerr use that address; external access through Plex's own Remote Access (no tunnel route).
- Media mounted at the same path as on the host (`/Volume2/data`, `/Volume1/Media`), so libraries migrated from the native app stay valid.
- Config in `appdata/plex` (`Library/Application Support/Plex Media Server`); transcode and download temp files in `/Volume3/ssd/plex-transcode` (`/transcode` in the container), outside backups.
- Hardware transcoding (Quick Sync, requires Plex Pass): `devices: /dev/dri` + `group_add` with `RENDER_GID` (GID of `/dev/dri/renderD128`, in `.env`). The linuxserver image also fixes groups on its own. Check that the session shows "(hw)" in the Dashboard.
- Migrating from the native app: stop the app, copy the `Plex Media Server` folder (including `Preferences.xml`, which keeps the server identity, no `PLEX_CLAIM` needed) to `appdata/plex/Library/Application Support/`, delete `Codecs` and `Cache`, `chown` to PUID:PGID and start the container. Turn off "Empty trash automatically" first, to be safe.

---

## 6. Flows

### 6.1 Movies and TV

```
Trakt (watchlist/lists) ──> Agregarr (missing items) ──┐
Seerr (request, rarely used) ──────────────────────────┴──> Sonarr / Radarr ──> Prowlarr (indexers)
                                                                 │
                                                                 └──> qBittorrent (via Gluetun/ProtonVPN) ──> /Volume2/data
                                                                            │
                                                                            └──> cross-seed (seeds on other trackers)
Bazarr ──> subtitles  ·  Plex ──> playback  ·  Agregarr ──> Plex collections
Discord <── Sonarr/Radarr notifications
```

Content in `/Volume1/Media` is downloaded manually through qBittorrent, outside automation, and ignored by cross-seed.

### 6.2 Music

```
NaviBeat ──> Octo-fiesta ──> Qobuz (MP3 320 download)
                  │                 │
                  └──> Navidrome <──┘ /Volume3/ssd/musicoctofiesta ("curation" library)
Symfonium/Feishin ──> Navidrome        /Volume3/ssd/music (main library)
AudioMuse (+ laptop worker) ──> Navidrome plugin (similar tracks, mixes)
Digarr ──> Last.fm (discovery)
```

**Curation:** whatever Octo-fiesta downloads lands in `musicoctofiesta`. After listening and approving, move the files to `/Volume3/ssd/music`; Navidrome picks them up on the next scan.

### 6.3 Scrobbles

```
Spotify ──(dev app, polling)──┐
                              ├──> multi-scrobbler ──> Koito + ListenBrainz + Last.fm
Navidrome ──(ListenBrainz API)┘
```

- No direct scrobbling: Spotify is **disconnected** from Last.fm and ListenBrainz, and Last.fm is off in the Navidrome UI.
- MS does **not** read from ListenBrainz: if it read from and wrote to it, listens would loop.

---

## 7. Day-to-day operations

Always from `/Volume3/ssd`. The NAS has the newer plugin (`docker compose`); the old `docker-compose` binary does the same.

| Task | Command |
|---|---|
| Validate the compose file | `docker compose config --quiet` |
| Update everything | `docker compose pull && docker compose up -d` |
| Update one service | `docker compose pull <service> && docker compose up -d <service>` |
| Apply a `.env`/compose change | `docker compose up -d <service>` (recreates only what changed) |
| Force recreate | `docker compose up -d --force-recreate <service>` |
| Remove containers of deleted blocks | `docker compose up -d --remove-orphans` |
| Show status | `docker compose ps` |
| Logs | `docker compose logs --tail=100 -f <service>` |
| Prune old images | `docker image prune -a` |
| List running containers | `docker ps --format '{{.Names}}'` |

**Installing this compose file on the NAS**

1. Back up: `cp docker-compose.yml docker-compose.yml.bak-$(date +%F)`.
2. Copy the new `docker-compose.yml` over it.
3. `docker compose config --quiet` (must not warn about empty variables).
4. `docker compose up -d`. 22 containers should come up. If an "orphan" container from something disabled shows up, use `--remove-orphans`.

---

## 8. Troubleshooting

**qBittorrent "Up" but the WebUI won't open (after an update)**
1. `docker exec -it qbittorrent ps aux`: if `qbittorrent-nox` isn't listed, there's a stale lockfile.
2. Stop the container, delete `/Volume3/ssd/appdata/qbittorrent/qBittorrent/lockfile`, start it again.
3. Check the WebUI, the VPN connection and the "Connectable" status.

Check the lockfile before digging into network, VPN or ports.

**401 when opening torrent.example.com**: the domain is missing from *Server domains* in the qBittorrent WebUI.

**Compose warns "variable is not set"**: the variable isn't in `.env` or has spaces/quotes. See section 3.

**multi-scrobbler dashboard empty or a component in error**: recreate the container (`config.json` is only read at startup); make sure no variable is missing the `MS_` prefix; `docker logs --since 2m multi-scrobbler 2>&1 | grep -iE "spotify|lastfm|error"`.

**Can't log in to multi-scrobbler**: use the tunnel hostname, not the IP. To reset the password, set `ADMIN_RESET_PW` temporarily.

**Duplicate listens on Last.fm**: something is scrobbling directly again. Check that Spotify is disconnected at last.fm/settings/applications and that Last.fm is off in Navidrome (Personal).

**Koito import fails with `cannot unmarshal number ... listened_at`**: the ListenBrainz export came with decimal timestamps. Run [koito/fix_lb_floats.py](koito/fix_lb_floats.py) on the zip and put the result in `import/`.

**Subsonic app can't connect from outside**: check that the hostname wasn't added to an Access Application by mistake. Navidrome and Octo-fiesta must stay outside OTP.

**Seerr restarts in a loop or logs `EACCES`/permission denied on `/app/config`**: the folder isn't owned by UID 1000. Fix with `docker run --rm -v /Volume3/ssd/appdata/seerr:/data alpine chown -R 1000:1000 /data` and start it again.

**Plex shows no "(hw)" in the Dashboard while transcoding**: `docker exec plex ls -l /dev/dri` must list `renderD128`; `RENDER_GID` in `.env` must be its GID (`ls -ln /dev/dri`). If the device is `crw-------` (root only), the group isn't enough: the permission has to be opened on the host.

**qBittorrent/cross-seed `Exited (255)` or no WebUI after an internet outage**: Gluetun restarted and both stayed on the old network. `watch-gluetun.sh` fixes it within 30 min once Gluetun is *healthy*; by hand: `docker compose up -d --no-deps --force-recreate qbittorrent cross-seed`. If they didn't come back, check `logs/watch-gluetun.log` and `docker inspect -f '{{.State.Health.Status}}' gluetun`.

**NAS slow or freezing**: make sure `audiomuse-worker` wasn't re-enabled on the NAS by mistake (`docker ps`).

---

## 9. Backup, recovery and plan B

### 9.1 Automatic backup (Kopia)

| What | How |
|---|---|
| Source | `/Volume3/ssd/appdata` and `/Volume3/ssd/obsidian`, mounted read-only in the `kopia` container |
| Excluded | `navidrome/cache`; Plex `Cache`, `Logs`, `Codecs` and `Crash Reports`; `audiomuse/postgres`, `redis` and `temp`; `kopia/cache` and `logs`; `syncthing/index-*`; `metube/downloads`; any `logs/` and `*.log`. Plex transcode temp files already live outside appdata |
| Databases | Before each snapshot, the script writes to `appdata/_backup/`: a `pg_dump` of AudioMuse (`postgres/audiomusedb.dump`) and a consistent copy (`sqlite3 .backup`) of every SQLite database in appdata, except Plex (has its own backup) and Syncthing |
| Secrets | The script copies `docker-compose*.yml`, `.env` (as `stack/env`) and the scripts into `appdata/_backup/stack/`. `digarr.env` is already in appdata. Everything is encrypted in the repository |
| Main repository | `/Volume2/data/backup/kopia` (HDD, a different disk from the source), encrypted and deduplicated |
| Replicas | `rclone sync` of the repository to a cloud drive (OneDrive) and to a computer on the LAN (SMB share). `rclone.conf` in `appdata/kopia/rclone` |
| Schedule | A file in `/etc/cron.d/` (on TOS 7, `crontab -e` is lost on reboot). Full backup overnight and a second, replica-only run in the evening, when the computer is usually on. TOS's `docker` binary is outside cron's PATH: the script has to add it |
| Retention | Latest 10, 14 daily, 8 weekly, 12 monthly, 2 yearly (global policy) |
| Web UI | `http://NAS_IP:51515` (user and password `KOPIA_SERVER_*` from `.env`) |

**Repository password (`KOPIA_PASSWORD`)**: without it no copy can be read. Keep it in your password manager, off the NAS. The `DIGARR_ENCRYPTION_KEY` is also kept separately.

**Restore**: from the UI (Snapshots > Restore to `/restore`, which is `/Volume3/ssd/kopia-restore`) or, if the NAS is lost, with KopiaUI on another computer pointed at a replica. Postgres: `pg_restore --clean`. SQLite: stop the container, copy over, delete `-wal`/`-shm`.

### 9.2 Rebuilding from scratch or moving to new hardware

1. Install Docker on the new host and restore `/Volume3/ssd` (compose, `.env`, appdata) and the media paths. If restoring from Kopia, compose and `.env` are in `appdata/_backup/stack/`, and AudioMuse comes back with `pg_restore` of `_backup/postgres/audiomusedb.dump` (the `audiomuse/postgres` folder is not backed up).
2. Make sure the `PUID`/`PGID` user and group exist and own the folders (`chown -R <PUID>:<PGID>` where needed). Exception: `appdata/seerr` stays `1000:1000`.
3. `docker compose up -d`.
4. The tunnel comes back on its own: same `TUNNEL_TOKEN` and same container names, no route changes.
5. Point the AudioMuse worker on the laptop to the NAS's new IP.
6. Plex: comes up with the rest. Check `RENDER_GID` in `.env` (the render GID differs between hosts) and the media paths.

### 9.3 NAS down: scrobbles

Navidrome goes down with it, so only Spotify matters.

1. Reconnect Spotify directly to Last.fm (last.fm/settings/applications) and, optionally, to ListenBrainz (listenbrainz.org/settings/music-services).
2. When the NAS is back, **disconnect them again** before listening any further.
3. MS, with `scrobbleBacklog: true`, recovers the last ~50 Spotify listens. Whatever went straight to Last.fm/LB during the outage may show up twice there. Koito doesn't duplicate.
4. Long outage (more than ~50 tracks): export just that range from Last.fm or ListenBrainz and import it into Koito with `KOITO_IMPORT_AFTER_UNIX`/`KOITO_IMPORT_BEFORE_UNIX`. Remove the variables afterwards.

### 9.4 Reverting to the old scrobble setup

Restore `appdata/multi-scrobbler/config.json.bak-lb-source`, remove `ND_LISTENBRAINZ_BASEURL` from Navidrome, recreate MS and Navidrome, turn Last.fm and ListenBrainz back on in Navidrome with the real tokens, and reconnect Spotify to Last.fm and ListenBrainz.

### 9.5 Future alternative: Navidrome only, no multi-scrobbler

If Spotify goes away: Navidrome sends straight to Koito, and Koito forwards to ListenBrainz through its native relay. Compose snippets in [docker-compose.inactive.yml](docker-compose.inactive.yml). In Navidrome, the ListenBrainz token becomes the Koito API key. After testing, remove the `multi-scrobbler` block and run `docker compose up -d --remove-orphans`. Not tested yet.

---

## 10. Inactive services

Full blocks in [docker-compose.inactive.yml](docker-compose.inactive.yml). Data kept in `appdata`.

| Service | Port | Reason | To re-enable |
|---|---|---|---|
| Tautulli | 8282 | Not in use right now | Copy the block |
| YACReader Library Server | 8180 | Reading happens in other apps | Copy the block |
| Stirling-PDF | 8081 | Not in use | Copy the block + `STIRLING_*` in `.env` |
| AudioMuse worker (on the NAS) | — | NAS instability; the worker runs on the laptop | Copy the block (only if the laptop goes away) |
| Octo-fiesta with Deezer | — | Qobuz handles multi-artist metadata better | Swap the `Qobuz__*` lines for `Deezer__*` |

**YACReader commands** (with the service running):

```sh
docker exec yacreaderlibrary-server YACReaderLibraryServer create-library mangas /mangas
docker exec yacreaderlibrary-server YACReaderLibraryServer add-library comics /comics
docker exec yacreaderlibrary-server YACReaderLibraryServer list-libraries
docker exec yacreaderlibrary-server YACReaderLibraryServer update-library /mangas
docker exec yacreaderlibrary-server YACReaderLibraryServer remove-library <name>
```

---

## 11. Possible improvements

- [ ] **Navidrome and Octo-fiesta**: for extra protection, test the Service Token again with each client app (Symfonium supports headers through its proxy setting) or restrict by country in Cloudflare. Since Octo-fiesta uses the Navidrome admin credentials, that password must be strong.
- [ ] **Stirling**: remove its hostname from the tunnel and from Application 2 while the service is inactive (frees a slot for another hostname).
- [ ] **Seerr**: after a few days running fine, delete `appdata/jellyseerr` (the copy kept for rollback) and the old `fallenbagel/jellyseerr` image.
- [ ] **`latest` images**: consider pinning Koito and multi-scrobbler versions.

---

## 12. Changelog

| Date | Change |
|---|---|
| Jun 2026 | Tunnel routes switched from IP to container name |
| Oct 14, 2026 | Main compose file reorganized; Tautulli, YACReader and Stirling disabled |
| Oct 15, 2026 | Agregarr moved to the `bitr8/agregarr` fork |
| By Oct 14, 2026 | AudioMuse (worker moved to the Windows laptop) and Digarr added |
| Before Nov 24, 2026 | Octo-fiesta + curation library in Navidrome |
| Nov 24, 2026 | Octo-fiesta switched from Deezer to Qobuz |
| Dec 4–5, 2026 | Koito and multi-scrobbler; ListenBrainz history import |
| Dec 5, 2026 | Scrobbles centralized in multi-scrobbler (Spotify + Navidrome → Koito, ListenBrainz, Last.fm) |
| Dec 5, 2026 | Compose split into active/inactive, env.example and this documentation |
| Dec 8, 2026 | Documented the Trakt → Agregarr → Radarr/Sonarr flow (missing list items) |
| Dec 9, 2026 | Jellyseerr (deprecated) replaced by Seerr (`ghcr.io/seerr-team/seerr`): service, container and config folder renamed to `seerr`, `init: true`, config owned by 1000:1000, tunnel route changed to `http://seerr:5055` |
| Dec 17, 2026 | qBittorrent and cross-seed now come back on their own after a Gluetun drop: `depends_on` with `service_healthy` + `restart: true`, plus `watch-gluetun.sh` in cron every 30 min |
| Dec 16, 2026 | Rewind added (`bernardogiordano/rewind`, port 42000), reads `navidrome.db` read-only; published at `rewind.example.com` behind Access OTP |
| Dec 12, 2026 | MeTube added (`ghcr.io/alexta69/metube`, port 8082, data in `appdata/metube`), published at `metube.example.com` behind its own Access Application, for one-off audio downloads |
| Dec 11, 2026 | Plex moved from the native TOS app to the `plex` container (`lscr.io/linuxserver/plex`, host network, `/dev/dri` + `group_add`), because the native app stopped coming back on its own after outages |
| Dec 11, 2026 | Kopia added to the stack (port 51515): daily snapshot of appdata and Obsidian with Postgres and SQLite dumps, repository on the HDD, replicas to cloud and a LAN computer |
