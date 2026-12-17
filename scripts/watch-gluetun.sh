#!/bin/sh
# =====================================================
# Brings qBittorrent and cross-seed back after a Gluetun drop
# (TerraMaster F2-424, TOS 7)
# File on the NAS: /Volume3/ssd/scripts/watch-gluetun.sh
# Scheduled every 30 min in /etc/cron.d/watch-gluetun
#
# Why: qbittorrent and cross-seed use network_mode service:gluetun.
# When Gluetun restarts on its own (internet outage, router reboot),
# both get stuck in the old network namespace or stop with Exited (255),
# and Docker's restart: unless-stopped does not bring them back.
#
# On each run:
#   1. If Gluetun is not running and "healthy", do nothing (wait).
#   2. For each listed service: if it is stopped, or running in a network
#      other than the current Gluetun's, recreate it with
#      docker compose up -d --no-deps --force-recreate <service>.
#   3. Checks that qBittorrent's listen port matches the VPN's current
#      forwarded port and fixes it through the API (localhost, no password).
#   When everything is fine, nothing is written to the log.
#
# Manual run:  sh /Volume3/ssd/scripts/watch-gluetun.sh
# Diagnosis only (changes nothing):  sh /Volume3/ssd/scripts/watch-gluetun.sh --test
# =====================================================

STACK_DIR="/Volume3/ssd"
LOG_DIR="/Volume3/ssd/logs"
LOG="$LOG_DIR/watch-gluetun.log"
LOG_MAX_KB=512

VPN="gluetun"                       # VPN container name
SERVICES="qbittorrent cross-seed"   # services (and containers) on the VPN network

# On TOS 7 the docker binary is outside cron's default PATH.
PATH="/Volume1/@apps/DockerEngine/dockerd/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
export PATH

TEST=0
[ "$1" = "--test" ] && TEST=1

mkdir -p "$LOG_DIR"
if [ -f "$LOG" ] && [ "$(du -k "$LOG" | cut -f1)" -gt "$LOG_MAX_KB" ]; then
  mv -f "$LOG" "$LOG.old"
fi
log() {
  if [ "$TEST" = 1 ]; then echo "$*"; return; fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

if docker compose version >/dev/null 2>&1; then
  DC="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
  DC="docker-compose"
else
  log "ERROR: docker compose not found."; exit 1
fi

# lock: never run twice at once (nor during the update script)
LOCK="/tmp/watch-gluetun.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  # stale lock (older than 30 min) from a run that died: remove it
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +30 2>/dev/null)" ]; then
    rmdir "$LOCK" 2>/dev/null; mkdir "$LOCK" 2>/dev/null || exit 0
  else
    exit 0
  fi
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT INT TERM
if [ -d /tmp/update-containers.lock ]; then
  [ "$TEST" = 1 ] && echo "Update in progress; exiting."
  exit 0
fi

# network namespace of a container: inode of /proc/<pid>/ns/net
netns_of() {
  pid=$(docker inspect -f '{{.State.Pid}}' "$1" 2>/dev/null)
  [ -n "$pid" ] && [ "$pid" != "0" ] && readlink "/proc/$pid/ns/net" 2>/dev/null
}

# VPN forwarded port -> qBittorrent listen port.
# Gluetun only tells qBittorrent when the VPN connects; if qBittorrent was
# down at that moment, it keeps the old port. Fix it when they differ.
sync_port() {
  port=$(docker exec "$VPN" cat /tmp/gluetun/forwarded_port 2>/dev/null | tr -dc '0-9')
  [ -n "$port" ] || return 0
  n=0; current=""
  while [ $n -lt 12 ]; do   # up to 2 min for the WebUI after a recreate
    current=$(docker exec "$VPN" wget -qO- http://127.0.0.1:8080/api/v2/app/preferences 2>/dev/null | grep -o '"listen_port":[0-9]*' | cut -d: -f2)
    [ -n "$current" ] && break
    n=$((n+1)); sleep 10
  done
  [ -n "$current" ] || { log "Could not read qBittorrent's port (WebUI down?)."; return 0; }
  [ "$current" = "$port" ] && return 0
  if [ "$TEST" = 1 ]; then echo "TEST: would set qBittorrent port $current -> $port"; return 0; fi
  docker exec "$VPN" wget -qO- --post-data "json={\"listen_port\":$port}" http://127.0.0.1:8080/api/v2/app/setPreferences >/dev/null 2>&1 \
    && log "qBittorrent port set: $current -> $port." \
    || log "ERROR setting qBittorrent port to $port."
}

# 1) Gluetun must be up and healthy
VPN_STATUS=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' "$VPN" 2>/dev/null)
case "$VPN_STATUS" in
  "running healthy"|"running no-healthcheck") ;;
  *)
    [ "$TEST" = 1 ] && echo "Gluetun not ready yet ($VPN_STATUS). Nothing to do."
    exit 0;;
esac
VPN_ID=$(docker inspect -f '{{.Id}}' "$VPN")
VPN_NETNS=$(netns_of "$VPN")

# 2) check each service
RECREATE=""
for s in $SERVICES; do
  state=$(docker inspect -f '{{.State.Status}}' "$s" 2>/dev/null)
  if [ "$state" != "running" ]; then
    RECREATE="$RECREATE $s"; log "$s is '${state:-missing}'."
    continue
  fi
  # case 1: Gluetun was recreated (new ID) and the service points to the old one
  mode=$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$s" 2>/dev/null)
  case "$mode" in
    container:"$VPN_ID"|container:"$VPN") ;;
    *) RECREATE="$RECREATE $s"; log "$s points to another network ($mode)."; continue;;
  esac
  # case 2: Gluetun restarted (same ID) and the service stayed in the old netns
  ns=$(netns_of "$s")
  if [ -n "$VPN_NETNS" ] && [ -n "$ns" ] && [ "$ns" != "$VPN_NETNS" ]; then
    RECREATE="$RECREATE $s"; log "$s stayed in Gluetun's old network ($ns, current $VPN_NETNS)."
  fi
done

if [ -z "$RECREATE" ]; then
  [ "$TEST" = 1 ] && echo "All good: $SERVICES on Gluetun's network ($VPN_STATUS)."
  sync_port
  exit 0
fi

if [ "$TEST" = 1 ]; then
  echo "TEST: would recreate:$RECREATE"; exit 0
fi

cd "$STACK_DIR" || { log "ERROR: $STACK_DIR not found"; exit 1; }
log "Recreating:$RECREATE"
if $DC up -d --no-deps --force-recreate $RECREATE >> "$LOG" 2>&1; then
  log "OK:$RECREATE back up."
  sync_port
else
  log "ERROR: failed to recreate:$RECREATE (retrying in 30 min)."
  exit 1
fi
exit 0
