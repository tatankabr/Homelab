# Koito + multi-scrobbler in the stack

> This guide records the rollout in two stages: first with ListenBrainz as the source (sections 1 to 6), then with everything centralized in multi-scrobbler (section "Plan: everything centralized in multi-scrobbler"), which is the setup in use. The main compose file already has the final version.

Versions checked in December 2026: Koito v0.3.2 (`gabehf/koito:latest`), multi-scrobbler 0.21.4.

## The flow (first stage)

```
Spotify ───┐
           ├──> ListenBrainz ──(multi-scrobbler reads)──> Koito
Navidrome ─┘
Spotify / Navidrome ──> Last.fm   (unchanged)
```

- **Nothing existing changes.** Navidrome keeps sending directly to Last.fm and ListenBrainz. Spotify stays connected to Last.fm and ListenBrainz.
- multi-scrobbler has a single source, your ListenBrainz account, polled periodically. It forwards everything that shows up there to Koito.
- Why ListenBrainz and not Last.fm: Koito is compatible with the ListenBrainz API. ListenBrainz listens carry MusicBrainz IDs when available, and Koito uses them to match artists and albums. Also, ListenBrainz only needs a token, no app or API key.
- The downside: Koito now depends on ListenBrainz. The ListenBrainz–Spotify integration polls Spotify history periodically, so Spotify listens may arrive late. Every now and then you need to reconnect Spotify at listenbrainz.org/settings/music-services.
- Koito v0.3 uses embedded SQLite: no Postgres needed. **Do not** set `KOITO_DATABASE_URL` (on v0.3+ the container won't start).

## 1. Files

- [compose-koito.yml](compose-koito.yml): paste into `services:` in `/Volume3/ssd/docker-compose.yml` (suggestion: in the MUSIC section, after AudioMuse).
- [config.json](config.json): copy to `/Volume3/ssd/appdata/multi-scrobbler/config.json`. It contains no secrets: it reads everything from the environment via `[[NAME]]`.

## 2. New variables in `/Volume3/ssd/.env` (names only)

```
# --- Koito ---
KOITO_DEFAULT_USERNAME=     # [S] only used on first start
KOITO_DEFAULT_PASSWORD=     # [S] only used on first start
KOITO_API_KEY=              # [S] copy from the Koito UI (step 4)

# --- multi-scrobbler ---
LISTENBRAINZ_TOKEN=         # [S] listenbrainz.org/settings (User token)
LISTENBRAINZ_USERNAME=
```

## 3. Folders (on the NAS, over SSH)

```sh
mkdir -p /Volume3/ssd/appdata/koito /Volume3/ssd/appdata/multi-scrobbler
chown <PUID>:<PGID> /Volume3/ssd/appdata/multi-scrobbler
```

Koito runs as root inside the container (official image), so its folder doesn't need chown.

## 4. Start Koito first

```sh
cd /Volume3/ssd
docker compose up -d koito
docker logs -f koito
```

1. Open `http://NAS_IP:4110`, press `\` (or the gear icon) and log in with the username/password from `.env`.
2. Under **Settings → API Keys**, copy the key. Outside https the copy button doesn't work: click the key and copy it by hand. Paste it into `KOITO_API_KEY` in `.env`.

## 5. Start multi-scrobbler

```sh
docker compose up -d multi-scrobbler
docker logs -f multi-scrobbler
```

Open `http://NAS_IP:9078`. The `listenbrainz` (source) and `koito` (client) cards should be green. Play a track. Once it shows up on ListenBrainz, it should reach Koito within a few minutes.

## 6. Cloudflare Tunnel + Access (optional)

Only needed for access from outside. Nothing external needs to talk to these services.

| Hostname | Service |
|---|---|
| `koito.example.com` | `http://koito:4110` |
| `scrobbler.example.com` | `http://multi-scrobbler:9078` |

Put both behind Access with OTP, like the other admin services. If you won't publish multi-scrobbler, change `BASE_URL` in the compose file to `http://NAS_IP:9078`.

## If something goes wrong

- **Empty multi-scrobbler dashboard**: `config.json` is only read at startup, so recreate the container (`docker compose up -d --force-recreate multi-scrobbler`). Don't pass `KOITO_*` variables to the container, because MS tries to build a client "from ENV" and fails. That's why the compose file uses `MS_*`. Every entry in `config.json` needs `configureAs` (`source`/`client`).
- **Can't log in to multi-scrobbler**: with `BASE_URL` on https, the cookie is https-only. Log in through the tunnel hostname, not the IP. To change the password, set `ADMIN_RESET_PW` temporarily.
- **ListenBrainz import fails with `cannot unmarshal number ... listened_at`**: run [fix_lb_floats.py](fix_lb_floats.py) on the zip in `import_complete/` and put the result in `import/`.
- **Listens don't reach Koito**: check the `listenbrainz` card in the multi-scrobbler dashboard and `docker logs multi-scrobbler`. Make sure the listen already shows up on listenbrainz.org.
- **Spotify listens disappeared from ListenBrainz**: reconnect Spotify at listenbrainz.org/settings/music-services.
- **Koito `latest` broke after an update**: pin the tag (`gabehf/koito:v0.3.2`) until a fix is out.

## If the NAS goes down

> Applies to the first-stage setup, with ListenBrainz as the source. After centralizing everything in multi-scrobbler, follow **Plan B** in the next section.

ListenBrainz keeps receiving listens (Spotify and Navidrome send to it directly) even with the NAS off. When multi-scrobbler comes back, it fetches recent ListenBrainz history and forwards it to Koito; this was confirmed in practice.

Limit: on restart it only fetches the **last 100 listens**. In practice exactly 100 came through and an earlier day was cut in the middle. The multi-scrobbler docs don't mention this number. It covers roughly 6 to 8 hours of listening. Beyond that, or if in doubt:

1. Generate a fresh export at listenbrainz.org/settings/export.
2. Fix the timestamps with [fix_lb_floats.py](fix_lb_floats.py) if the export still comes with decimal `listened_at` values.
3. In the `koito` block of the compose file, set only the missing range, as Unix timestamps: `KOITO_IMPORT_AFTER_UNIX` (start of the outage) and `KOITO_IMPORT_BEFORE_UNIX` (when multi-scrobbler came back and had already caught up on recent listens).
4. Put the zip in `appdata/koito/import/` and run `docker compose up -d koito`. After the import, remove both variables.

## Plan: everything centralized in multi-scrobbler

Decision: turn off direct scrobbling and make multi-scrobbler (MS) the single exit point, accepting the dependency on the NAS. Plan B, for when the NAS is down, is further below.

```
Spotify ──(dev app, polling)─────┐
                                 ├──> multi-scrobbler ──> Koito + ListenBrainz + Last.fm
Navidrome ──(ListenBrainz API)───┘
```

File: [config-centralized.json](config-centralized.json). It replaces the current `config.json`. The `listenbrainz` source is **removed** from the file: if MS read from ListenBrainz and also wrote to it, listens would loop and duplicate in Koito.

**None of this requires restarting Koito.** Only multi-scrobbler and Navidrome are recreated.

### Preparation (can be done anytime)

1. **Spotify app** (developer.spotify.com → Create app, tick Web API). The owner must have a **Premium** account, a Spotify requirement since March 2026. Redirect URI: `https://scrobbler.example.com/callback`.
2. **`.env`**, with new variables (names only):
```
SPOTIFY_CLIENT_ID=        # [S]
SPOTIFY_CLIENT_SECRET=    # [S]
MS_NAVIDROME_TOKEN=       # [S] make one up (openssl rand -hex 16)
```
   Last.fm reuses the Navidrome API key (`ND_LASTFM_APIKEY`/`ND_LASTFM_SECRET`). Account authorization is done separately, in the MS dashboard.
3. **Compose**: in the `multi-scrobbler` block, add to the 4 existing `MS_*` lines:
```yaml
      - MS_SPOTIFY_ID=${SPOTIFY_CLIENT_ID}
      - MS_SPOTIFY_SECRET=${SPOTIFY_CLIENT_SECRET}
      - MS_NAVIDROME_TOKEN=${MS_NAVIDROME_TOKEN}
      - MS_LASTFM_KEY=${ND_LASTFM_APIKEY}
      - MS_LASTFM_SECRET=${ND_LASTFM_SECRET}
```
   Inside the container, always use the `MS_` prefix. Names like `SPOTIFY_*`, `LASTFM_*` or `KOITO_*` make MS try to create components "from ENV" and fail.

   In the `navidrome` block, add:
```yaml
      ND_LISTENBRAINZ_BASEURL: http://multi-scrobbler:9078/1/
```
   Keep `ND_LASTFM_ENABLED`, `ND_LASTFM_APIKEY` and `ND_LASTFM_SECRET`: Navidrome uses that key to fetch artist info, not just to scrobble.

### Switchover (do it when you're not listening to music)

1. **Turn off direct Spotify scrobbling:**
   - Last.fm: last.fm/settings/applications → disconnect Spotify.
   - ListenBrainz: listenbrainz.org/settings/music-services → Spotify → disable.
2. **Swap the MS config and start it:**
```sh
cp /Volume3/ssd/appdata/multi-scrobbler/config.json /Volume3/ssd/appdata/multi-scrobbler/config.json.bak-lb-source
# copy config-centralized.json over config.json
chown <PUID>:<PGID> /Volume3/ssd/appdata/multi-scrobbler/config.json
chmod 600 /Volume3/ssd/appdata/multi-scrobbler/config.json
cd /Volume3/ssd && docker compose up -d --force-recreate multi-scrobbler navidrome
```
3. **Authorize in the MS dashboard** (https://scrobbler.example.com): on the **spotify** card, use (Re)authenticate. Do the same on the **lastfm** card and approve access on Last.fm.
4. **Navidrome**, under **Personal**:
   - **Last.fm**: turn it off (MS takes over).
   - **ListenBrainz**: turn it off and back on using the value of `MS_NAVIDROME_TOKEN` as the token, not the real ListenBrainz token.
5. **Test:** play a track in Navidrome and another on Spotify. In the MS dashboard, each should show up under the right source and be sent to `koito`, `listenbrainz` and `lastfm`. Check all three.
6. **Spotify backlog** (`scrobbleBacklog: true`): enabled from the start. It recovers Spotify listens after an outage. On first authorization, check the dashboard for any old Spotify listen being resent. If so, it's a one-off and can be deleted by hand.

**Rolling back:** restore `config.json.bak-lb-source`, remove `ND_LISTENBRAINZ_BASEURL`, recreate MS and Navidrome, turn Last.fm and ListenBrainz back on in Navidrome with the real tokens, and reconnect Spotify to Last.fm and ListenBrainz.

### Qobuz

Nothing needed. Qobuz is only used as Octo-fiesta's download source, and everything you listen to plays through Navidrome, which already goes through multi-scrobbler.

### Plan B: NAS down

Navidrome goes down with it, so only Spotify matters.

1. Reconnect Spotify directly to Last.fm (last.fm/settings/applications) and, optionally, to ListenBrainz (music-services).
2. When the NAS is back, **disconnect** Spotify from Last.fm and ListenBrainz again before listening any further.
3. MS, with `scrobbleBacklog: true`, fetches recent Spotify history (up to about 50 tracks) and forwards it. MS says it deduplicates what it already recorded, but whatever went straight to Last.fm and ListenBrainz during the outage may show up twice there. Koito only receives through MS, so it doesn't duplicate.
4. Long outage (more than ~50 Spotify tracks): for Koito, export just that range from Last.fm or ListenBrainz and import it with `KOITO_IMPORT_AFTER_UNIX`/`KOITO_IMPORT_BEFORE_UNIX` (see "If the NAS goes down").

## Future alternative: Navidrome only, no multi-scrobbler

If Spotify goes away, you can take multi-scrobbler and ListenBrainz out of Koito's path:

```
Navidrome ──(ListenBrainz API)──> Koito ──(relay)──> ListenBrainz
Navidrome ──> Last.fm   (native, unchanged)
```

1. **Koito** (compose, `koito` block):
```yaml
      - KOITO_ENABLE_LBZ_RELAY=true
      - KOITO_LBZ_RELAY_URL=https://api.listenbrainz.org/1
      - KOITO_LBZ_RELAY_TOKEN=${LISTENBRAINZ_TOKEN}
```
2. **Navidrome** (compose, `navidrome` block):
```yaml
      ND_LISTENBRAINZ_BASEURL: http://koito:4110/apis/listenbrainz/1/
```
3. `docker compose up -d koito navidrome`.
4. In Navidrome: **Personal → ListenBrainz**, turn it off and back on using the **Koito API key** as the token, not the ListenBrainz token.
5. Play a track and check that it shows up in Koito and on listenbrainz.org.
6. If everything works: remove the `multi-scrobbler` block from the compose file and run `docker compose up -d --remove-orphans`.

Pros: one fewer container, and Koito receives instantly without depending on ListenBrainz. Cons: ListenBrainz now depends on Koito, which the project itself calls "unstable". Navidrome keeps failed scrobbles in an internal queue and retries later, which lowers the risk when Koito is down, but I haven't confirmed how that behaves with the relay.

Not tested yet: confirm in step 4 that Navidrome accepts the token, since it validates the token against Koito itself.

## Importing history (optional)

On first run, multi-scrobbler only sends recent listens. To bring in the past, Koito automatically imports files placed in `/Volume3/ssd/appdata/koito/import/` on restart. Use the `.zip` export from listenbrainz.org/settings/export, with `listenbrainz` in the filename.

You can limit the period with `KOITO_IMPORT_AFTER_UNIX` / `KOITO_IMPORT_BEFORE_UNIX`. On the N95, use `KOITO_THROTTLE_IMPORTS_MS=50` so the import doesn't bog it down.

## Sources

- Koito: docs in the gabehf/Koito repository (`docs/src/content/docs/…`: installation, configuration, importing)
- multi-scrobbler: https://foxxmd.github.io/multi-scrobbler/installation/ , https://multi-scrobbler.netlify.app/configuration/clients/koito/ , `config/listenbrainz.json.example` in the repository
