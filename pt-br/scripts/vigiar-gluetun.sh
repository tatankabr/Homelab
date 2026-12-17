#!/bin/sh
# =====================================================
# Religa qBittorrent e cross-seed depois de uma queda do Gluetun
# (TerraMaster F2-424, TOS 7)
# Arquivo no NAS: /Volume3/ssd/scripts/vigiar-gluetun.sh
# Agendado a cada 30 min em /etc/cron.d/vigiar-gluetun
#
# Por que existe: qbittorrent e cross-seed usam network_mode service:gluetun.
# Quando o Gluetun reinicia sozinho (queda de internet, roteador reiniciado),
# os dois ficam presos na rede antiga ou param com Exited (255), e o
# restart: unless-stopped do Docker não os traz de volta.
#
# O que faz, a cada execução:
#   1. Se o Gluetun não está rodando e "healthy", não faz nada (espera).
#   2. Para cada serviço da lista: se está parado, ou rodando numa rede
#      diferente da do Gluetun atual, recria com
#      docker compose up -d --no-deps --force-recreate <serviço>.
#   3. Confere se a porta de escuta do qBittorrent é a porta encaminhada
#      atual da VPN e corrige pela API (localhost, sem senha).
#   Quando está tudo certo, não escreve nada no log.
#
# Uso manual:  sh /Volume3/ssd/scripts/vigiar-gluetun.sh
# Só diagnóstico (não muda nada):  sh /Volume3/ssd/scripts/vigiar-gluetun.sh --teste
# =====================================================

STACK_DIR="/Volume3/ssd"
LOG_DIR="/Volume3/ssd/logs"
LOG="$LOG_DIR/vigiar-gluetun.log"
LOG_MAX_KB=512

VPN="gluetun"                       # nome do container da VPN
SERVICOS="qbittorrent cross-seed"   # serviços (e containers) na rede da VPN

# O docker do TOS 7 fica fora do PATH padrão do cron.
PATH="/Volume1/@apps/DockerEngine/dockerd/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
export PATH

TESTE=0
[ "$1" = "--teste" ] && TESTE=1

mkdir -p "$LOG_DIR"
if [ -f "$LOG" ] && [ "$(du -k "$LOG" | cut -f1)" -gt "$LOG_MAX_KB" ]; then
  mv -f "$LOG" "$LOG.old"
fi
log() {
  if [ "$TESTE" = 1 ]; then echo "$*"; return; fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

if docker compose version >/dev/null 2>&1; then
  DC="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
  DC="docker-compose"
else
  log "ERRO: docker compose não encontrado."; exit 1
fi

# trava: não roda duas vezes ao mesmo tempo (nem junto com a atualização de domingo)
LOCK="/tmp/vigiar-gluetun.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  # trava velha (mais de 30 min) de uma execução que morreu: remove
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +30 2>/dev/null)" ]; then
    rmdir "$LOCK" 2>/dev/null; mkdir "$LOCK" 2>/dev/null || exit 0
  else
    exit 0
  fi
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT INT TERM
if [ -d /tmp/atualizar-containers.lock ]; then
  [ "$TESTE" = 1 ] && echo "Atualização em andamento; saindo."
  exit 0
fi

# rede (namespace) de um container: inode de /proc/<pid>/ns/net
rede_de() {
  pid=$(docker inspect -f '{{.State.Pid}}' "$1" 2>/dev/null)
  [ -n "$pid" ] && [ "$pid" != "0" ] && readlink "/proc/$pid/ns/net" 2>/dev/null
}

# porta encaminhada pela VPN -> porta de escuta do qBittorrent.
# O Gluetun só avisa o qBittorrent quando a VPN conecta; se o qBittorrent
# estava fora nessa hora, fica com a porta velha. Corrige se diferente.
sincronizar_porta() {
  porta=$(docker exec "$VPN" cat /tmp/gluetun/forwarded_port 2>/dev/null | tr -dc '0-9')
  [ -n "$porta" ] || return 0
  n=0; atual=""
  while [ $n -lt 12 ]; do   # até 2 min para a WebUI subir depois de recriar
    atual=$(docker exec "$VPN" wget -qO- http://127.0.0.1:8080/api/v2/app/preferences 2>/dev/null | grep -o '"listen_port":[0-9]*' | cut -d: -f2)
    [ -n "$atual" ] && break
    n=$((n+1)); sleep 10
  done
  [ -n "$atual" ] || { log "Não consegui ler a porta do qBittorrent (WebUI fora?)."; return 0; }
  [ "$atual" = "$porta" ] && return 0
  if [ "$TESTE" = 1 ]; then echo "TESTE: ajustaria porta do qBittorrent $atual -> $porta"; return 0; fi
  docker exec "$VPN" wget -qO- --post-data "json={\"listen_port\":$porta}" http://127.0.0.1:8080/api/v2/app/setPreferences >/dev/null 2>&1 \
    && log "Porta do qBittorrent ajustada: $atual -> $porta." \
    || log "ERRO ao ajustar a porta do qBittorrent para $porta."
}

# 1) Gluetun precisa estar de pé e saudável
VPN_STATUS=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}sem-healthcheck{{end}}' "$VPN" 2>/dev/null)
case "$VPN_STATUS" in
  "running healthy"|"running sem-healthcheck") ;;
  *)
    [ "$TESTE" = 1 ] && echo "Gluetun ainda não está pronto ($VPN_STATUS). Nada a fazer."
    exit 0;;
esac
VPN_ID=$(docker inspect -f '{{.Id}}' "$VPN")
VPN_REDE=$(rede_de "$VPN")

# 2) confere cada serviço
RECRIAR=""
for s in $SERVICOS; do
  estado=$(docker inspect -f '{{.State.Status}}' "$s" 2>/dev/null)
  if [ "$estado" != "running" ]; then
    RECRIAR="$RECRIAR $s"; log "$s está '${estado:-inexistente}'."
    continue
  fi
  # caso 1: o Gluetun foi recriado (ID novo) e o serviço aponta para o antigo
  modo=$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$s" 2>/dev/null)
  case "$modo" in
    container:"$VPN_ID"|container:"$VPN") ;;
    *) RECRIAR="$RECRIAR $s"; log "$s aponta para outra rede ($modo)."; continue;;
  esac
  # caso 2: o Gluetun reiniciou (mesmo ID) e o serviço ficou na rede antiga
  rede=$(rede_de "$s")
  if [ -n "$VPN_REDE" ] && [ -n "$rede" ] && [ "$rede" != "$VPN_REDE" ]; then
    RECRIAR="$RECRIAR $s"; log "$s ficou na rede antiga do Gluetun ($rede, atual $VPN_REDE)."
  fi
done

if [ -z "$RECRIAR" ]; then
  [ "$TESTE" = 1 ] && echo "Tudo certo: $SERVICOS na rede do Gluetun ($VPN_STATUS)."
  sincronizar_porta
  exit 0
fi

if [ "$TESTE" = 1 ]; then
  echo "TESTE: recriaria:$RECRIAR"; exit 0
fi

cd "$STACK_DIR" || { log "ERRO: não achei $STACK_DIR"; exit 1; }
log "Recriando:$RECRIAR"
if $DC up -d --no-deps --force-recreate $RECRIAR >> "$LOG" 2>&1; then
  log "OK:$RECRIAR de volta."
  sincronizar_porta
else
  log "ERRO: falhou ao recriar:$RECRIAR (nova tentativa em 30 min)."
  exit 1
fi
exit 0
