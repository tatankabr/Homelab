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
 │ Music          navidrome · octo-fiesta · digarr ·                   │
 │                audiomuse (+ postgres + redis)                       │
 │ Scrobbles      multi-scrobbler · koito                              │
 │ Utilities      metube (yt-dlp, one-off downloads)                   │
 │ Sync           syncthing                                            │
 └─────────────────────────────────────────────────────────────────────┘

 Outside compose:  Plex (native TOS app)
                   AudioMuse worker (Windows laptop, local network)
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
| 22000 tcp/udp, 21027 udp | syncthing | same | Sync and discovery |

Ports reserved for inactive or planned services: 8081 (Stirling), 8180 (YACReader), 8282 (Tautulli), 42000 (Rewind).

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
| audiomuse | Sonic analysis (web UI) | `ghcr.io/neptunehub/audiomuse-ai` |
| audiomuse-postgres | AudioMuse database | `postgres:15-alpine` |
| audiomuse-redis | AudioMuse queue | `redis:7-alpine` |
| koito | Listening stats | `gabehf/koito` |
| multi-scrobbler | Scrobble hub | `foxxmd/multi-scrobbler` |
| metube | One-off video/audio downloads (yt-dlp) | `ghcr.io/alexta69/metube` |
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

### 5.6 Plex (outside Docker)

Installed through the TOS 7 app center. Not affected by `docker compose up/down`. Agregarr and Seerr talk to it.

### 5.7 MeTube

yt-dlp web UI, since Dec 12, 2026, to download video or audio only from a link (YouTube and hundreds of other sites). Used by me and by a musician friend, who downloads through the browser.
- Published at `https://metube.example.com`, route `http://metube:8081`. Local network: port 8082.
- **No login.** Anyone who opens the page sees everyone's queue, and can download and delete. That's why it sits behind Access OTP in **its own Application** (section 4.2), with a policy holding only the emails of the people who use it. Never add the friend's email to the shared policies.
- How to download: paste the link, choose **Audio** and the format (MP3, M4A, Opus, FLAC...) and click **Add**. When it finishes, the file name in the **Completed** list becomes a link and the file downloads straight to the user's computer.
- Files in `appdata/metube/downloads`; queue and history in `appdata/metube/state`. Removing an item from the list also deletes the file (`DELETE_FILE_ON_TRASHCAN=true`). Keep the downloads out of the backup.
- `DEFAULT_OPTION_PLAYLIST_ITEM_LIMIT=1`: a playlist link downloads only the first item unless the limit is changed in the UI.
- If YouTube starts refusing ("confirm you're not a bot"), update the image (yt-dlp ships in it) or upload cookies through the UI.
- **Don't enable `ALLOW_YTDL_OPTIONS_OVERRIDES`**: with the page open to someone else, it would allow running commands in the container.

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
4. `docker compose up -d`. 20 containers should come up. If an "orphan" container from something disabled shows up, use `--remove-orphans`.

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

**NAS slow or freezing**: make sure `audiomuse-worker` wasn't re-enabled on the NAS by mistake (`docker ps`).

---

## 9. Backup, recovery and plan B

### 9.1 What to back up

- `/Volume3/ssd/docker-compose.yml`
- `/Volume3/ssd/.env`
- All of `/Volume3/ssd/appdata/` (includes `digarr.env`, the MS `config.json`, the cross-seed `config.js` and the databases)
- The `DIGARR_ENCRYPTION_KEY`, kept **separately** from regular backups
- The `.env` values in the password manager

For consistent backups of Postgres (AudioMuse) and SQLite (Koito, Navidrome), stop the containers before copying or use `pg_dump` for Postgres.

### 9.2 Rebuilding from scratch or moving to new hardware

1. Install Docker on the new host and restore `/Volume3/ssd` (compose, `.env`, appdata) and the media paths.
2. Make sure the `PUID`/`PGID` user and group exist and own the folders (`chown -R <PUID>:<PGID>` where needed). Exception: `appdata/seerr` stays `1000:1000`.
3. `docker compose up -d`.
4. The tunnel comes back on its own: same `TUNNEL_TOKEN` and same container names, no route changes.
5. Point the AudioMuse worker on the laptop to the NAS's new IP.
6. Reinstall Plex through the new host's app system.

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
| Rewind | 42000 | Only sketched, not deployed | TBD |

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
| Dec 12, 2026 | MeTube added (`ghcr.io/alexta69/metube`, port 8082, data in `appdata/metube`), published at `metube.example.com` behind its own Access Application, for one-off audio downloads |
