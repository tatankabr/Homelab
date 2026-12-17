# Homelab TerraMaster F2-424: documentação do stack

Versão pública e sanitizada da documentação do meu homelab. Domínio, tokens, usuários e demais segredos foram trocados por placeholders (ver README.md).

Arquivos que acompanham este documento, na mesma pasta:

| Arquivo | Vai para | Conteúdo |
|---|---|---|
| [docker-compose.yml](docker-compose.yml) | `/Volume3/ssd/docker-compose.yml` | Só os 20 serviços ativos |
| [docker-compose.inativos.yml](docker-compose.inativos.yml) | Guardar junto, não usar no dia a dia | Serviços e trechos desativados |
| [env.example](env.example) | Modelo do `/Volume3/ssd/.env` | Nomes de todas as variáveis, sem valores |
| [digarr.env.example](digarr.env.example) | Modelo do `/Volume3/ssd/appdata/digarr/digarr.env` | Variáveis do Digarr |
| [koito/config-centralizado.json](koito/config-centralizado.json) | `/Volume3/ssd/appdata/multi-scrobbler/config.json` | Fontes e destinos do multi-scrobbler |

---

## Sumário

1. [Visão geral](#1-visão-geral)
2. [Hardware e armazenamento](#2-hardware-e-armazenamento)
3. [Arquivos críticos e segredos](#3-arquivos-críticos-e-segredos)
4. [Rede e acesso externo](#4-rede-e-acesso-externo)
5. [Serviços ativos](#5-serviços-ativos)
6. [Fluxos](#6-fluxos)
7. [Operação do dia a dia](#7-operação-do-dia-a-dia)
8. [Solução de problemas](#8-solução-de-problemas)
9. [Backup, recuperação e plano B](#9-backup-recuperação-e-plano-b)
10. [Serviços inativos](#10-serviços-inativos)
11. [Melhorias possíveis](#11-melhorias-possíveis)
12. [Histórico de mudanças](#12-histórico-de-mudanças)

---

## 1. Visão geral

Um NAS TerraMaster roda tudo num **único Docker Compose** (`/Volume3/ssd/docker-compose.yml`). O acesso externo passa só pelo **Cloudflare Tunnel**: nenhuma porta do roteador é aberta.

```
                         Internet
                            │
                 Cloudflare (Tunnel + Access)
                            │
                      cloudflared ── rede Docker (nomes de container)
                            │
 ┌──────────────────────────┼─────────────────────────────────────────┐
 │ Downloads      gluetun (ProtonVPN) ─┬─ qbittorrent                  │
 │                                      └─ cross-seed                   │
 │ Automação      prowlarr · sonarr · radarr · bazarr · seerr ·         │
 │                agregarr                                             │
 │ Música         navidrome · octo-fiesta · digarr · rewind ·          │
 │                audiomuse (+ postgres + redis)                       │
 │ Scrobbles      multi-scrobbler · koito                              │
 │ Utilitários    metube (yt-dlp, downloads avulsos)                   │
 │ Mídia          plex (network_mode: host, Quick Sync via /dev/dri)    │
 │ Sync           syncthing                                            │
 │ Backup         kopia (repositório no HDD → nuvem + computador)      │
 └─────────────────────────────────────────────────────────────────────┘

 Fora do compose:  Worker do AudioMuse (notebook Windows, rede local)
```

**Princípios adotados**

- **Um stack só.** Tudo no mesmo compose e na mesma rede Docker, para os containers se acharem pelo nome.
- **Túnel por nome de container**, nunca por IP: o Cloudflare aponta para `navidrome:4533`, não para `192.168.x.x:4533`. Migrar de hardware não exige mexer nas rotas.
- **Segredos fora do compose**: em `.env`, `digarr.env` e lidos pelo `config.json` do multi-scrobbler via `[[MS_*]]`.
- **Um usuário não-root** (`PUID`/`PGID`, definidos no `.env`) em tudo que aceita. Use o UID/GID do seu usuário no NAS (`id <usuário>`).
- **Interfaces administrativas atrás do Cloudflare Access (OTP por e-mail).** As exceções são o Navidrome e o Octo-fiesta, usados por apps clientes, que ficam só com a autenticação própria (ver seção 4).
- **Dados no SSD** (`/Volume3/ssd/appdata`); mídia grande nos HDDs.

---

## 2. Hardware e armazenamento

| Item | Detalhe |
|---|---|
| NAS | TerraMaster F2-424 |
| CPU | Intel N95 |
| RAM | 8 GB |
| Sistema | TOS 7 |
| Notebook auxiliar | Notebook Windows (32 GB RAM, GPU), roda o worker do AudioMuse. Compose numa pasta própria |

### Volumes

| Caminho | Disco | Conteúdo |
|---|---|---|
| `/Volume3/ssd` | SSD | Compose, `.env`, appdata, música, Obsidian |
| `/Volume3/ssd/appdata/<serviço>` | SSD | Configuração e dados persistentes de cada container |
| `/Volume3/ssd/music` | SSD | Biblioteca musical principal (~30 mil faixas) |
| `/Volume3/ssd/musicoctofiesta` | SSD | Downloads do Octo-fiesta, em curadoria |
| `/Volume3/ssd/obsidian` | SSD | Vault do Obsidian (sincronizado pelo Syncthing) |
| `/Volume2/data` | HDD | Downloads e mídia principal: `movies`, `tv`, `anime`, `comics`, `mangas`, `books` |
| `/Volume1/Media` | HDD menor | `series-manuais`, `filmes-manuais`, `anime` (fora da automação) |

`/Volume2/data` é montado como `/data` no qBittorrent, Sonarr, Radarr, Bazarr e cross-seed. Usar o mesmo caminho em todos permite hardlinks e movimentações instantâneas.

---

## 3. Arquivos críticos e segredos

| Arquivo | Para que serve |
|---|---|
| `/Volume3/ssd/docker-compose.yml` | O stack inteiro |
| `/Volume3/ssd/.env` | Variáveis `${...}` do compose. Modelo: [env.example](env.example) |
| `/Volume3/ssd/appdata/digarr/digarr.env` | `env_file` do Digarr, inclusive a `DIGARR_ENCRYPTION_KEY` |
| `/Volume3/ssd/appdata/multi-scrobbler/config.json` | Fontes e destinos de scrobble (sem segredo dentro; `chmod 600`, dono `PUID`) |
| `/Volume3/ssd/appdata/cross-seed/config.js` | Senha do qBittorrent e URLs Torznab do Prowlarr |

**Onde ficam os valores reais:** no gerenciador de senhas (chaves do Last.fm, API key do Prowlarr etc.). Este documento só cita nomes de variáveis.

**Cuidados com o `.env`**

- Formato `NOME=valor`, sem espaço ao redor do `=`, sem aspas e sem comentário na mesma linha. Em 05/12/2026, espaços sobrando fizeram o Compose ler variáveis vazias.
- Para conferir sem expor valores: `awk -F= '/^[A-Z_]+=/{print $1, length($2)}' /Volume3/ssd/.env`
- Editar pelo Bloco de Notas via compartilhamento do Windows pode salvar como `.env.txt` ou com quebras de linha do Windows (`sed -i 's/\r$//' .env` resolve).

**Lembrete importante:** se mudar a senha do qBittorrent, atualize também no **Radarr, Sonarr, Prowlarr, cross-seed (`config.js`) e em apps remotos de torrent no celular**.

---

## 4. Rede e acesso externo

### 4.1 Cloudflare Tunnel

- Domínio próprio (aqui `example.com`, placeholder) com DNS na Cloudflare.
- O container `cloudflared` roda com `TUNNEL_TOKEN` do `.env`.
- Rotas em: **Zero Trust → Networks → Connectors → (túnel) → Published Application Routes**.
- **Regra:** o Service de cada rota é `http://<nome-do-container>:<porta-interna>`, não a porta publicada no host. Exemplo: Digarr é `http://digarr:3000`, e não `:3001`.
- **qBittorrent é exceção de nome:** ele usa a rede do Gluetun, então a rota é `http://gluetun:8080`. Na WebUI do qBittorrent, em **Settings → WebUI → Server domains**, `torrent.example.com` precisa estar cadastrado, senão o túnel devolve 401.

### 4.2 Cloudflare Access

| Tipo | Usado em | Como funciona |
|---|---|---|
| **OTP por e-mail** | Todas as interfaces administrativas abertas no navegador | Código enviado ao(s) e-mail(s) autorizado(s) na policy; sessão válida por 30 dias |
| **OTP por e-mail, Application própria** | MeTube | Policy separada com o seu e-mail **e o de quem mais for usar** (ex.: um amigo). Separada de propósito: colocar o e-mail de outra pessoa na policy das Applications compartilhadas daria acesso a todos os hostnames delas |
| **Sem Access** | Octo-fiesta | Só HTTPS do túnel + autenticação Subsonic. Mesmo motivo do Navidrome: apps clientes não passam pelo OTP |
| **Sem Access** | Navidrome | Só HTTPS do túnel + usuário e senha do Navidrome. Um Service Token chegou a ser testado (policy *Service Auth*, cabeçalhos `CF-Access-Client-Id` e `CF-Access-Client-Secret`), mas algum app cliente (Symfonium ou Feishin) não conseguiu enviar os cabeçalhos |

No plano gratuito, cada Application protege até 5 hostnames. Por isso existem várias Applications, todas com a mesma policy de e-mail.

**Regra adotada:** interface administrativa usada pelo navegador fica atrás do Access OTP. Serviço consumido por app cliente (Subsonic, apps desktop, WebDAV etc.) não suporta OTP: use Service Token, se o app permitir cabeçalhos, ou só a autenticação nativa. Teste o cliente antes de proteger.

### 4.3 Hostnames

| Hostname | Rota (Service) | Proteção |
|---|---|---|
| `jelly.example.com` | `http://seerr:5055` | Access OTP (App 1) |
| `radarr.example.com` | `http://radarr:7878` | Access OTP (App 1) |
| `sonarr.example.com` | `http://sonarr:8989` | Access OTP (App 1) |
| `prowlarr.example.com` | `http://prowlarr:9696` | Access OTP (App 1) |
| `torrent.example.com` | `http://gluetun:8080` | Access OTP (App 1) |
| `agregarr.example.com` | `http://agregarr:7171` | Access OTP (App 2) |
| `bazarr.example.com` | `http://bazarr:6767` | Access OTP (App 2) |
| `syncthing.example.com` | `http://syncthing:8384` | Access OTP (App 2) |
| `stirling.example.com` | `http://stirling-pdf:8080` | Serviço **inativo**; app desktop não funciona com OTP |
| `octofiesta.example.com` | `http://octo-fiesta:8080` | Sem Access (só autenticação Subsonic) |
| `scrobbler.example.com` | `http://multi-scrobbler:9078` | Access OTP |
| `navidrome.example.com` | `http://navidrome:4533` | Sem Access (só autenticação do Navidrome) |
| `digarr.example.com` | `http://digarr:3000` | Access OTP |
| `koito.example.com` | `http://koito:4110` | Access OTP |
| `audiomuse.example.com` | `http://audiomuse:8000` | Access OTP |
| `metube.example.com` | `http://metube:8081` | Access OTP (Application própria, com o e-mail do amigo) |
| `rewind.example.com` | `http://rewind:4000` | Access OTP + login do Navidrome |

### 4.4 Portas no host (rede local)

| Porta host | Serviço | Porta interna | Observação |
|---|---|---|---|
| 2468 | cross-seed | 2468 | Publicada pelo gluetun |
| 3001 | digarr | 3000 | |
| 4110 | koito | 4110 | |
| 4533 | navidrome | 4533 | |
| 5055 | seerr | 5055 | |
| 5274 | octo-fiesta | 8080 | |
| 5432 | audiomuse-postgres | 5432 | Usada pelo worker do notebook |
| 6380 | audiomuse-redis | 6379 | 6379 já estava ocupada; usada pelo worker do notebook |
| 6767 | bazarr | 6767 | |
| 7171 | agregarr | 7171 | |
| 7878 | radarr | 7878 | |
| 8000 | audiomuse | 8000 | |
| 8080 | qbittorrent | 8080 | Publicada pelo gluetun |
| 8082 | metube | 8081 | 8081 no host fica reservada ao Stirling |
| 8384 | syncthing | 8384 | Web UI |
| 8990 | sonarr | 8989 | 8989 é usada pelo TOS 7 |
| 9078 | multi-scrobbler | 9078 | |
| 9696 | prowlarr | 9696 | |
| 42000 | rewind | 4000 | Roda como root (ver 5.3) |
| 51515 | kopia | 51515 | Interface web; só rede local, sem rota no túnel |
| 32400 (+ portas de descoberta do Plex) | plex | iguais | `network_mode: host`, sem mapeamento |
| 22000 tcp/udp, 21027 udp | syncthing | iguais | Sync e descoberta |

Portas reservadas para serviços inativos ou planejados: 8081 (Stirling), 8180 (YACReader), 8282 (Tautulli).

---

## 5. Serviços ativos

### Resumo

| Serviço | Função | Imagem |
|---|---|---|
| gluetun | VPN ProtonVPN com port forwarding | `qmcgaw/gluetun` |
| qbittorrent | Cliente torrent | `lscr.io/linuxserver/qbittorrent` |
| cross-seed | Cross-seed automático | `ghcr.io/cross-seed/cross-seed:6` |
| prowlarr | Indexadores | `lscr.io/linuxserver/prowlarr` |
| sonarr | Séries | `lscr.io/linuxserver/sonarr` |
| radarr | Filmes | `lscr.io/linuxserver/radarr` |
| bazarr | Legendas | `lscr.io/linuxserver/bazarr` |
| seerr | Pedidos de mídia (sucessor do Jellyseerr) | `ghcr.io/seerr-team/seerr` |
| agregarr | Coleções/listas no Plex; baixa ausentes de listas do Trakt via Radarr/Sonarr | `bitr8/agregarr` |
| navidrome | Servidor de música (Subsonic) | `deluan/navidrome` |
| octo-fiesta | Proxy Subsonic com downloads do Qobuz | `ghcr.io/v1ck3s/octo-fiesta` |
| digarr | Descoberta musical (Last.fm) | `docker.io/iuliandita/digarr` |
| rewind | Retrospectiva estilo Wrapped das escutas do Navidrome | `bernardogiordano/rewind` |
| audiomuse | Análise sônica (interface) | `ghcr.io/neptunehub/audiomuse-ai` |
| audiomuse-postgres | Banco do AudioMuse | `postgres:15-alpine` |
| audiomuse-redis | Fila do AudioMuse | `redis:7-alpine` |
| koito | Estatísticas de escuta | `gabehf/koito` |
| multi-scrobbler | Hub de scrobbles | `foxxmd/multi-scrobbler` |
| metube | Downloads avulsos de vídeo/áudio (yt-dlp) | `ghcr.io/alexta69/metube` |
| plex | Servidor de mídia (filmes e séries), transcode por hardware | `lscr.io/linuxserver/plex` |
| kopia | Backup criptografado e versionado do appdata e do Obsidian | `kopia/kopia` |
| syncthing | Sincronização de arquivos | `lscr.io/linuxserver/syncthing` |
| cloudflared | Cloudflare Tunnel | `cloudflare/cloudflared` |

### 5.1 Downloads

**Gluetun**
- ProtonVPN via OpenVPN, servidores no Brasil, `VPN_PORT_FORWARDING=on`.
- Os comandos `VPN_PORT_FORWARDING_UP/DOWN_COMMAND` informam a porta encaminhada ao qBittorrent pela API dele, automaticamente.
- Variáveis: `OPENVPN_USER`, `OPENVPN_PASSWORD` (credenciais OpenVPN do painel do ProtonVPN, não o login da conta).
- Dados: `appdata/gluetun`.

**qBittorrent**
- `network_mode: service:gluetun`: todo o tráfego sai pela VPN. Se o Gluetun cai, o qBittorrent fica sem rede (comportamento desejado).
- **Volta sozinho depois de queda do Gluetun.** Com `network_mode: service:gluetun`, quando o Gluetun reinicia (internet caiu, roteador reiniciado), qBittorrent e cross-seed ficam presos na rede antiga ou param com `Exited (255)`, e o `restart: unless-stopped` não os traz de volta. Duas peças resolvem:
  - `depends_on: gluetun: {condition: service_healthy, restart: true}` nos dois: quando o *compose* reinicia ou recria o Gluetun (atualização de domingo, `up -d`), eles esperam o Gluetun ficar saudável e são reiniciados junto. Exige Compose 2.17 ou mais novo.
  - `scripts/vigiar-gluetun.sh` no cron a cada 30 min (`/etc/cron.d/vigiar-gluetun`, usuário com acesso ao Docker): se o Gluetun está *healthy* e algum dos dois está parado ou numa rede diferente da do Gluetun atual, recria só ele com `docker compose up -d --no-deps --force-recreate`. Também confere se a porta de escuta do qBittorrent é a porta encaminhada atual (`/tmp/gluetun/forwarded_port`) e corrige pela API, porque o Gluetun só avisa o qBittorrent na hora em que a VPN conecta. Não faz nada enquanto o Gluetun não estiver saudável, e só escreve no log (`logs/vigiar-gluetun.log`) quando age. Diagnóstico sem mudar nada: `sh scripts/vigiar-gluetun.sh --teste`.

```sh
cat > /etc/cron.d/vigiar-gluetun <<'CRON'
SHELL=/bin/sh
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/30 * * * * root sh /Volume3/ssd/scripts/vigiar-gluetun.sh
CRON
chmod 644 /etc/cron.d/vigiar-gluetun
```
- Volumes: `/data` (Volume2), `/comics`, e os três diretórios do Volume1, fora da automação.
- Na primeira execução, a senha temporária aparece em `docker logs qbittorrent`. Em **Tools → Options → WebUI**, trocar usuário e senha e marcar *bypass authentication for clients on localhost*.

**cross-seed**
- Também na rede do Gluetun; fala com o qBittorrent em `localhost:8080` e com o Prowlarr em `prowlarr:9696`.
- Configuração em `appdata/cross-seed/config.js`. Pontos principais:
  - `action: "inject"`, `matchMode: "flexible"`, `linkDirs: ["/data"]`, `linkCategory: "cross-seed"`, `duplicateCategories: false`.
  - `blockList` ignora as categorias `filmes-manuais` e `series-manuais`.
  - `rssCadence: 30` min, `searchCadence: 1440` min, `searchLimit: 400`, `delay: 30` s.
  - `torrentClients`: `qbittorrent:http://<usuário>:<senha>@localhost:8080`.
  - `torznab`: uma URL por indexador do Prowlarr, `http://prowlarr:9696/<id>/api?apikey=<chave>` (mesma chave para todos, no gerenciador de senhas).
- **Ao adicionar um indexador no Prowlarr:** acrescente a URL Torznab no `config.js` e reinicie o cross-seed.

### 5.2 Indexadores e automação

- **Prowlarr**: indexadores, sincronizados com Sonarr e Radarr (Settings → Apps, chave de API de cada um). Cliente de download: qBittorrent em `gluetun:8080`.
- **Sonarr / Radarr**: root folders dentro de `/data`. Cliente de download: qBittorrent. Notificações no Discord: **Settings → Connect → Discord**, com a Webhook URL do canal (Discord → canal → Integrations → Webhooks), gatilhos *On Download* e *On Upgrade*.
- **Bazarr**: legendas para o que está em `/data`.
- **Seerr** (antigo Jellyseerr): pedidos de filmes e séries, encaminhados ao Sonarr/Radarr. Pouco usado desde que as listas do Trakt passaram pelo Agregarr. Publicado como `jelly.example.com`. Desde 09/12/2026 usa a imagem oficial `ghcr.io/seerr-team/seerr` (o Jellyseerr foi descontinuado e virou Seerr; os dados são migrados sozinhos no primeiro start).
  - Diferente dos outros serviços, roda como o usuário `node` da imagem (UID 1000), sem `PUID`/`PGID`: a pasta `appdata/seerr` precisa pertencer a `1000:1000`. O bloco do compose precisa de `init: true`.
- **Agregarr**: desde 15/10/2026 usa o fork `bitr8/agregarr` (o original parou de receber atualizações). Drop-in, mesmos volumes. Repositório: https://github.com/bitr8/agregarr-dev.
  - **Listas do Trakt → downloads:** o Agregarr lê listas do Trakt (por exemplo, a watchlist) e cria coleções no Plex a partir delas. Com a opção de baixar itens ausentes ligada na coleção, o que ainda não está na biblioteca vai **direto para o Radarr (filmes) e o Sonarr (séries)**. Assim, para adicionar algo, basta colocá-lo numa lista do Trakt.
  - Intervalo de sincronização definido por lista: o padrão para listas que mudam com frequência (como a watchlist) e um período bem maior para listas estáveis.
  - Por causa dessa integração, o Seerr ficou pouco usado e é em parte redundante.

Referências: [Servarr Wiki](https://wiki.servarr.com/), [TRaSH Guides](https://trash-guides.info/).

### 5.3 Música

**Navidrome**
- Bibliotecas (Settings → Libraries): `/music` (principal) e `/musicoctofiesta` (curadoria). Ambas montadas somente leitura. `/musicoctofiesta` precisa ser montada separada, não dentro de `/music`.
- `ND_AGENTS: audiomuseai,lastfm,deezer`: o plugin do AudioMuse fornece similares, mixes e rádio. `ND_PLUGINS_ENABLED` e `ND_PLUGINS_AUTORELOAD` precisam estar ligados.
- Last.fm: a chave (`ND_LASTFM_APIKEY`/`SECRET`, app "Navidrome" no Last.fm) continua no compose para biografias e imagens. **O scrobble do Last.fm fica desligado na UI** (Personal), porque quem scrobbla é o multi-scrobbler.
- `ND_LISTENBRAINZ_BASEURL` aponta para o multi-scrobbler. Na UI, **Personal → ListenBrainz** fica ligado com o token igual a `MS_NAVIDROME_TOKEN`, e não com o token real do ListenBrainz.
- Clientes: Symfonium (Android) e Feishin. Publicado sem Cloudflare Access: a proteção externa é só o login do Navidrome, então use senha forte e não reaproveite a senha de admin em outros lugares.
- Imagens de artistas pelo Spotify (opcional, não configurado): `ND_SPOTIFY_ID`/`ND_SPOTIFY_SECRET`, de um app em developer.spotify.com.

**Octo-fiesta**
- Proxy Subsonic na frente do Navidrome: busca no Qobuz o que não está na biblioteca e baixa para `/Volume3/ssd/musicoctofiesta`.
- Conecta ao Navidrome em `http://navidrome:4533` com usuário admin (`SUBSONIC_ADMIN_*`).
- Qobuz em MP3 320, `STORAGE_MODE=Permanent`, pastas `{artist}/{year} - {album}/{disc}_{track} - {title}`.
- Clientes (NaviBeat no Android e Windows) apontam para `https://octofiesta.example.com` com as credenciais Subsonic, e não para o Navidrome direto.
- O Qobuz é usado **só como fonte de download**: a escuta acontece no Navidrome, e os scrobbles já passam pelo multi-scrobbler.
- Deezer desativado em 24/11/2026 (ver seção 10).

**Digarr**
- Descoberta musical integrada ao Last.fm, com banco PGlite embutido (`DATABASE_URL` e `DB_HOST` vazios de propósito).
- Container endurecido: `read_only`, `cap_drop: ALL`, `no-new-privileges`, limite de 768 MB e 2 CPUs.
- `digarr.env`: `DIGARR_ENCRYPTION_KEY` (gerar com `openssl rand -hex 32`; **sem ela os dados criptografados se perdem**), `DIGARR_INITIAL_USERNAME`, `DIGARR_INITIAL_PASSWORD`, `LASTFM_USERNAME`, `LASTFM_API_KEY`, `ALLOWED_ORIGIN`, `DIGARR_ALLOW_INSECURE_COOKIES`.
- Publicado em `https://digarr.example.com`. Com o túnel, o `digarr.env` deve ter `ALLOWED_ORIGIN=https://digarr.example.com` e `DIGARR_ALLOW_INSECURE_COOKIES=false`, sem linhas duplicadas e sem barra no fim da URL. A origem precisa ser exatamente a URL aberta no navegador: com ela em https, o login pelo IP local (`:3001`) deixa de funcionar.

**Rewind**
- Retrospectiva estilo "Spotify Wrapped" (por ano ou de todo o período): top músicas, artistas, álbuns e gêneros, relógio de escuta, sequências, música do mês. Cada card exporta como imagem e cada slide toca uma música da biblioteca.
- Lê o `navidrome.db` direto, montado **somente leitura** (`appdata/navidrome:/data:ro`). Só enxerga o que foi tocado no Navidrome (scrobble nativo, Navidrome ≥ 0.59); o que veio do Spotify fica de fora. Para a visão completa, use a retrospectiva do Koito.
- Capas e áudio passam pelo próprio Rewind, que repassa para `NAVIDROME_URL=http://navidrome:4533` (rede interna). Não tem banco próprio: nada a incluir no backup.
- Modo multiusuário (sem `NAVIDROME_USER`/`NAVIDROME_API_KEY`): login com usuário e senha do Navidrome. A sessão fica num cookie cifrado com `REWIND_SESSION_SECRET`; trocar esse valor desloga todo mundo.
- **Roda como root** (exceção ao PUID/PGID): a imagem traz `/app/dist/web` com permissão 700 do root e, com outro usuário, responde "Cannot GET /". Compensado com `read_only: true` e `no-new-privileges`.
- Publicado em `https://rewind.example.com` atrás do Access OTP. Rede local: porta 42000.
- Se aparecer vazio ou quebrado depois de uma atualização do Navidrome (a v0.64 trocou os IDs internos), saia e entre de novo.

**AudioMuse-AI**
- Análise acústica da biblioteca: Similar Songs, Instant Mix, rádio, Music Map, Song Paths, busca semântica.
- No NAS ficam `audiomuse` (interface flask, porta 8000), `audiomuse-postgres` (análises e índices) e `audiomuse-redis` (fila). Dados em `appdata/audiomuse/{postgres,redis,temp}`, no SSD.
- **O worker roda no notebook Windows.** No NAS ele analisava ~30 músicas/h e deixava o sistema instável. O worker do notebook acessa `IP_DO_NAS:5432` (Postgres) e `IP_DO_NAS:6380` (Redis), por isso essas portas ficam publicadas na rede local. Não publique essas portas no túnel. O notebook precisa estar ligado para a análise avançar.
- Integração com o Navidrome feita pelo Setup Wizard (URL, usuário e senha do Navidrome). Análise de letras desligada no início.
- Mais workers podem ser adicionados em outras máquinas da rede apontando para o mesmo Postgres e Redis.

### 5.4 Scrobbles

**multi-scrobbler (MS)**
- Hub único de scrobbles desde 05/12/2026. Fontes: `spotify` (app de dev, polling, `scrobbleBacklog: true`) e `navidrome` (tipo `endpointlz`, recebe pela API compatível com ListenBrainz). Destinos: `koito`, `listenbrainz` e `lastfm`.
- Painel em `https://scrobbler.example.com`. Com `BASE_URL` em https, o login só funciona pelo hostname, não pelo IP. Para reautorizar Spotify ou Last.fm, use o **ícone de cadeado** no card.
- `config.json` em `appdata/multi-scrobbler/` (cópia de `koito/config-centralizado.json`). Só é lido no start: depois de editar, `docker compose up -d --force-recreate multi-scrobbler`. Cada entrada precisa de `configureAs`.
- Dentro do container, toda variável usa o prefixo `MS_`. Nomes `KOITO_*`, `SPOTIFY_*` ou `LASTFM_*` fazem o MS tentar montar componentes "por ENV" e falhar.
- Scrobble acontece com metade da música ou 4 minutos; pausar e voltar não gera escuta duplicada.
- App do Spotify: o dono precisa ter conta Premium (exigência desde 09/03/2026). Redirect URI: `https://scrobbler.example.com/callback`.

**Koito**
- Estatísticas e retrospectiva das escutas. Recebe tudo só pelo MS.
- v0.3.x com SQLite embutido: **não defina `KOITO_DATABASE_URL`**.
- `KOITO_FORCE_TZ=${TZ}`, `KOITO_LOGIN_GATE=true`. A API key (Settings → API Keys) vai em `KOITO_API_KEY` no `.env`.
- Import de histórico: coloque o `.zip` em `appdata/koito/import/` e reinicie; o Koito move o arquivo para `import_complete/`. Limite o intervalo com `KOITO_IMPORT_AFTER_UNIX`/`KOITO_IMPORT_BEFORE_UNIX` e alivie o N95 com `KOITO_THROTTLE_IMPORTS_MS=50`. **Não reinicie o Koito durante um import.**
- Se uma atualização do `latest` quebrar, fixe a tag (ex.: `gabehf/koito:v0.3.2`).
- Guia detalhado da implantação: [koito/guia-koito.md](koito/guia-koito.md).

### 5.5 Sincronização e acesso

**Syncthing**
- Pastas: `/obsidian`, `/music`, `/books`, `/musicoctofiesta`. Web UI na 8384, publicada como `syncthing.example.com`.

**cloudflared**
- Ver seção 4.

**Kopia**
- Backup diário do appdata e do Obsidian. Detalhes na seção 9.1.

### 5.6 Plex

Container `plex` desde 11/12/2026 (antes era o app nativo do TOS, que depois de uma atualização do sistema parou de voltar sozinho após quedas).
- `network_mode: host`: continua em `NAS_IP:32400`. Agregarr e Seerr usam esse endereço; acesso externo pelo Remote Access do próprio Plex (sem rota no túnel).
- Mídia montada com o mesmo caminho do host (`/Volume2/data`, `/Volume1/Media`), para as bibliotecas migradas do app nativo continuarem válidas.
- Config em `appdata/plex` (`Library/Application Support/Plex Media Server`); temporários de transcode e de downloads em `/Volume3/ssd/plex-transcode` (`/transcode` no container), fora do backup.
- Transcode por hardware (Quick Sync, requer Plex Pass): `devices: /dev/dri` + `group_add` com `RENDER_GID` (GID de `/dev/dri/renderD128`, no `.env`). A imagem da linuxserver também ajusta os grupos sozinha. Conferir no Painel se a sessão mostra "(hw)".
- Migração do app nativo: parar o app, copiar a pasta `Plex Media Server` (com o `Preferences.xml`, que mantém a identidade do servidor, sem `PLEX_CLAIM`) para `appdata/plex/Library/Application Support/`, apagar `Codecs` e `Cache`, `chown` para PUID:PGID e subir o container. Desligar "Esvaziar lixeira automaticamente" antes, por segurança.

---

## 6. Fluxos

### 6.1 Filmes e séries

```
Trakt (watchlist/listas) ──> Agregarr (itens ausentes) ──┐
Seerr (pedido, pouco usado) ──────────────────────────────┴──> Sonarr / Radarr ──> Prowlarr (indexadores)
                                                                    │
                                                                    └──> qBittorrent (via Gluetun/ProtonVPN) ──> /Volume2/data
                                                                               │
                                                                               └──> cross-seed (semeia em outros trackers)
Bazarr ──> legendas  ·  Plex ──> exibe  ·  Agregarr ──> coleções no Plex
Discord <── notificações do Sonarr/Radarr
```

O conteúdo em `/Volume1/Media` é baixado manualmente pelo qBittorrent, fora da automação, e ignorado pelo cross-seed.

### 6.2 Música

```
NaviBeat ──> Octo-fiesta ──> Qobuz (download MP3 320)
                  │                 │
                  └──> Navidrome <──┘ /Volume3/ssd/musicoctofiesta (biblioteca "curadoria")
Symfonium/Feishin ──> Navidrome        /Volume3/ssd/music (biblioteca principal)
AudioMuse (+ worker no notebook) ──> plugin no Navidrome (similares, mixes)
Digarr ──> Last.fm (descoberta)
```

**Curadoria:** o que é baixado pelo Octo-fiesta fica em `musicoctofiesta`. Depois de ouvir e aprovar, mova os arquivos para `/Volume3/ssd/music`; o Navidrome atualiza na próxima varredura.

### 6.3 Scrobbles

```
Spotify ──(app de dev, polling)──┐
                                 ├──> multi-scrobbler ──> Koito + ListenBrainz + Last.fm
Navidrome ──(API ListenBrainz)───┘
```

- Nenhum scrobble direto: o Spotify está **desconectado** do Last.fm e do ListenBrainz, e o Navidrome tem o Last.fm desligado na UI.
- O MS **não** lê do ListenBrainz: se lesse e escrevesse lá, as escutas entrariam em loop.

---

## 7. Operação do dia a dia

Sempre a partir de `/Volume3/ssd`. O NAS tem o plugin novo (`docker compose`); o antigo `docker-compose` também aparece em notas velhas e faz o mesmo.

| Tarefa | Comando |
|---|---|
| Validar o compose | `docker compose config --quiet` |
| Atualizar tudo | `docker compose pull && docker compose up -d` |
| Atualizar um serviço | `docker compose pull <serviço> && docker compose up -d <serviço>` |
| Aplicar mudança de `.env`/compose | `docker compose up -d <serviço>` (recria só o que mudou) |
| Forçar recriação | `docker compose up -d --force-recreate <serviço>` |
| Remover container de bloco apagado | `docker compose up -d --remove-orphans` |
| Ver estado | `docker compose ps` |
| Logs | `docker compose logs --tail=100 -f <serviço>` |
| Limpar imagens antigas | `docker image prune -a` |
| Ver containers rodando | `docker ps --format '{{.Names}}'` |

**Ao instalar este compose no NAS**

1. Backup: `cp docker-compose.yml docker-compose.yml.bak-$(date +%F)`.
2. Copie o novo `docker-compose.yml` por cima.
3. `docker compose config --quiet` (não pode dar aviso de variável vazia).
4. `docker compose up -d`. Devem subir 22 containers. Se aparecer container "órfão" de algo desativado, use `--remove-orphans`.


---

## 8. Solução de problemas

**qBittorrent "Up" mas WebUI não abre (após atualização)**
1. `docker exec -it qbittorrent ps aux`: se não aparece `qbittorrent-nox`, há um lockfile órfão.
2. Pare o container, remova `/Volume3/ssd/appdata/qbittorrent/qBittorrent/lockfile`, suba de novo.
3. Confira WebUI, conexão pela VPN e status "Connectable".

Verifique o lockfile antes de investigar rede, VPN ou portas.

**401 ao abrir torrent.example.com**: falta o domínio em *Server domains* na WebUI do qBittorrent.

**Compose avisa "variable is not set"**: a variável não está no `.env` ou tem espaço/aspas. Ver seção 3.

**Painel do multi-scrobbler vazio ou componente com erro**: recrie o container (o `config.json` só é lido no start); confira se não há variável sem prefixo `MS_`; `docker logs --since 2m multi-scrobbler 2>&1 | grep -iE "spotify|lastfm|error"`.

**Login do multi-scrobbler não entra**: use o hostname do túnel, não o IP. Para redefinir a senha, `ADMIN_RESET_PW` temporariamente.

**Escuta duplicada no Last.fm**: algo voltou a scrobblar direto. Confira se o Spotify está desconectado em last.fm/settings/applications e se o Last.fm está desligado no Navidrome (Personal).

**Import do Koito falha com `cannot unmarshal number ... listened_at`**: o export do ListenBrainz veio com horário decimal. Rode [koito/fix_lb_floats.py](koito/fix_lb_floats.py) sobre o zip e coloque o resultado em `import/`.

**App Subsonic não conecta de fora de casa**: confira se o hostname não foi colocado por engano numa Application do Access. Navidrome e Octo-fiesta precisam ficar fora do OTP.

**Seerr reiniciando em loop ou com `EACCES`/permission denied em `/app/config`**: a pasta não pertence ao UID 1000. Corrija com `docker run --rm -v /Volume3/ssd/appdata/seerr:/data alpine chown -R 1000:1000 /data` e suba de novo.

**Plex sem "(hw)" no Painel ao transcodificar**: `docker exec plex ls -l /dev/dri` deve listar `renderD128`; o `RENDER_GID` do `.env` precisa ser o GID dele (`ls -ln /dev/dri`). Se o dispositivo estiver `crw-------` (só root), o grupo não basta: é preciso liberar a permissão no host.

**qBittorrent/cross-seed `Exited (255)` ou sem WebUI depois de queda de internet**: o Gluetun reiniciou e os dois ficaram na rede antiga. O `vigiar-gluetun.sh` resolve em até 30 min depois que o Gluetun fica *healthy*; à mão: `docker compose up -d --no-deps --force-recreate qbittorrent cross-seed`. Se não voltou, veja `logs/vigiar-gluetun.log` e `docker inspect -f '{{.State.Health.Status}}' gluetun`.

**NAS lento ou travando**: confira se o `audiomuse-worker` não foi reativado no NAS por engano (`docker ps`).

---

## 9. Backup, recuperação e plano B

### 9.1 Backup automático (Kopia)

| O quê | Como |
|---|---|
| Origem | `/Volume3/ssd/appdata` e `/Volume3/ssd/obsidian`, montados só leitura no container `kopia` |
| Fora do backup | `navidrome/cache`; `Cache`, `Logs`, `Codecs` e `Crash Reports` do Plex; `audiomuse/postgres`, `redis` e `temp`; `kopia/cache` e `logs`; `syncthing/index-*`; `metube/downloads`; qualquer `logs/` e `*.log`. O transcode do Plex já fica fora do appdata |
| Bancos | Antes de cada snapshot, o script grava em `appdata/_backup/`: `pg_dump` do AudioMuse (`postgres/audiomusedb.dump`) e cópia consistente (`sqlite3 .backup`) de todos os SQLite do appdata, exceto Plex (tem backup próprio) e Syncthing |
| Segredos | O script copia `docker-compose*.yml`, `.env` (como `stack/env`) e os scripts para `appdata/_backup/stack/`. O `digarr.env` já está no appdata. Tudo fica criptografado no repositório |
| Repositório principal | `/Volume2/data/backup/kopia` (HDD, disco diferente da origem), criptografado e deduplicado |
| Réplicas | `rclone sync` do repositório para uma nuvem (OneDrive) e para um computador da rede (compartilhamento SMB). `rclone.conf` em `appdata/kopia/rclone` |
| Agenda | Arquivo em `/etc/cron.d/` (no TOS 7, `crontab -e` some no reboot). Backup completo de madrugada e uma segunda execução só de réplica à noite, quando o computador costuma estar ligado. O binário `docker` do TOS fica fora do PATH do cron: o script precisa incluí-lo |
| Retenção | 10 últimos, 14 diários, 8 semanais, 12 mensais, 2 anuais (política global) |
| Interface | `http://NAS_IP:51515` (usuário e senha `KOPIA_SERVER_*` do `.env`) |

**Senha do repositório (`KOPIA_PASSWORD`)**: sem ela nenhuma cópia pode ser lida. Guarde no gerenciador de senhas, fora do NAS. A `DIGARR_ENCRYPTION_KEY` também fica guardada separada.

**Restaurar**: pela interface (Snapshots > Restore para `/restore`, que é `/Volume3/ssd/kopia-restore`) ou, com o NAS perdido, pelo KopiaUI em outro computador conectando na réplica. Postgres: `pg_restore --clean`. SQLite: parar o container, copiar por cima, apagar `-wal`/`-shm`.

### 9.2 Reconstruir do zero ou migrar de hardware

1. Instale Docker no novo host e restaure `/Volume3/ssd` (compose, `.env`, appdata) e os caminhos de mídia. Se vier do Kopia, compose e `.env` estão em `appdata/_backup/stack/`, e o AudioMuse volta com `pg_restore` do `_backup/postgres/audiomusedb.dump` (a pasta `audiomuse/postgres` não entra no backup).
2. Garanta que o UID/GID do `PUID`/`PGID` exista e seja dono das pastas (`chown -R <PUID>:<PGID>` onde preciso). Exceção: `appdata/seerr` fica com `1000:1000`.
3. `docker compose up -d`.
4. O túnel volta sozinho: mesmo `TUNNEL_TOKEN` e mesmos nomes de container, sem mexer nas rotas.
5. Ajuste o worker do AudioMuse no notebook para o IP novo do NAS.
6. Plex: sobe junto. Confira `RENDER_GID` no `.env` (o GID do render muda de host para host) e os caminhos de mídia.

### 9.3 NAS fora do ar: scrobbles

O Navidrome cai junto, então só o Spotify importa.

1. Reconecte o Spotify direto no Last.fm (last.fm/settings/applications) e, se quiser, no ListenBrainz (listenbrainz.org/settings/music-services).
2. Quando o NAS voltar, **desconecte de novo** antes de ouvir mais.
3. O MS, com `scrobbleBacklog: true`, recupera as últimas ~50 escutas do Spotify. O que foi direto ao Last.fm/LB durante a queda pode aparecer em dobro lá. O Koito não duplica.
4. Queda longa (mais de ~50 músicas): exporte do Last.fm ou do ListenBrainz só o intervalo e importe no Koito com `KOITO_IMPORT_AFTER_UNIX`/`KOITO_IMPORT_BEFORE_UNIX`. Remova as variáveis depois.

### 9.4 Voltar ao arranjo antigo de scrobbles

Restaure `appdata/multi-scrobbler/config.json.bak-lb-source`, remova `ND_LISTENBRAINZ_BASEURL` do Navidrome, recrie MS e Navidrome, religue Last.fm e ListenBrainz no Navidrome com os tokens reais e reconecte o Spotify no Last.fm e no ListenBrainz.

### 9.5 Alternativa futura: só Navidrome, sem multi-scrobbler

Se o Spotify sair de cena: Navidrome envia direto ao Koito, e o Koito repassa ao ListenBrainz pelo relay nativo. Trechos de compose em [docker-compose.inativos.yml](docker-compose.inativos.yml). No Navidrome, o token do ListenBrainz passa a ser a API key do Koito. Depois de testar, remova o bloco `multi-scrobbler` e rode `docker compose up -d --remove-orphans`. Não testado ainda.

---

## 10. Serviços inativos

Blocos completos em [docker-compose.inativos.yml](docker-compose.inativos.yml). Dados preservados em `appdata`.

| Serviço | Porta | Motivo | Para reativar |
|---|---|---|---|
| Tautulli | 8282 | Sem uso no momento | Copiar bloco |
| YACReader Library Server | 8180 | Leitura feita no DC Infinite e no notebook | Copiar bloco |
| Stirling-PDF | 8081 | Sem uso | Copiar bloco + `STIRLING_*` no `.env` |
| AudioMuse worker (no NAS) | — | Instabilidade do NAS; worker roda no notebook | Copiar bloco (só se o notebook sair) |
| Octo-fiesta com Deezer | — | Qobuz trata melhor múltiplos artistas (24/11/2026) | Trocar linhas `Qobuz__*` por `Deezer__*` |

**Comandos do YACReader** (com o serviço ativo):

```sh
docker exec yacreaderlibrary-server YACReaderLibraryServer create-library mangas /mangas
docker exec yacreaderlibrary-server YACReaderLibraryServer add-library comics /comics
docker exec yacreaderlibrary-server YACReaderLibraryServer list-libraries
docker exec yacreaderlibrary-server YACReaderLibraryServer update-library /mangas
docker exec yacreaderlibrary-server YACReaderLibraryServer remove-library <nome>
```

---

## 11. Melhorias possíveis

- [ ] **Navidrome e Octo-fiesta**: para proteger mais, testar o Service Token em cada app cliente (o Symfonium aceita cabeçalhos pelo proxy) ou restringir por país no Cloudflare. Como o Octo-fiesta usa as credenciais de admin do Navidrome, essa senha precisa ser forte.
- [ ] **Stirling**: retirar o hostname do túnel e da Application 2 enquanto o serviço estiver inativo (libera vaga para outro hostname).
- [ ] **Seerr**: depois de alguns dias funcionando, apagar `appdata/jellyseerr` (cópia guardada para rollback) e a imagem antiga `fallenbagel/jellyseerr`.
- [ ] **Imagens `latest`**: considerar fixar versões do Koito e do multi-scrobbler.

---

## 12. Histórico de mudanças

| Data | Mudança |
|---|---|
| Jun/2026 | Rotas do túnel trocadas de IP para nome de container |
| 14/10/2026 | Compose principal reorganizado; Tautulli, YACReader e Stirling desativados |
| 15/10/2026 | Agregarr migrado para o fork `bitr8/agregarr` |
| Até 14/10/2026 | AudioMuse (worker movido para o notebook Windows) e Digarr adicionados |
| Antes de 24/11/2026 | Octo-fiesta + biblioteca de curadoria no Navidrome |
| 24/11/2026 | Octo-fiesta trocou Deezer por Qobuz |
| 08/12/2026 | Documentado o fluxo Trakt → Agregarr → Radarr/Sonarr (itens ausentes das listas) |
| 04-05/12/2026 | Koito e multi-scrobbler; import do histórico do ListenBrainz |
| 05/12/2026 | Scrobbles centralizados no multi-scrobbler (Spotify + Navidrome → Koito, ListenBrainz, Last.fm) |
| 05/12/2026 | Compose consolidado (ativos/inativos), env.example e esta documentação |
| 09/12/2026 | Jellyseerr (descontinuado) trocado pelo Seerr (`ghcr.io/seerr-team/seerr`): serviço, container e pasta de config renomeados para `seerr`, `init: true`, config com dono 1000:1000, rota do túnel trocada para `http://seerr:5055` |
| 17/12/2026 | qBittorrent e cross-seed passam a voltar sozinhos depois de queda do Gluetun: `depends_on` com `service_healthy` + `restart: true` e o script `vigiar-gluetun.sh` no cron a cada 30 min |
| 16/12/2026 | Rewind adicionado (`bernardogiordano/rewind`, porta 42000), lê o `navidrome.db` em somente leitura; publicado em `rewind.example.com` atrás do Access OTP |
| 12/12/2026 | MeTube adicionado (`ghcr.io/alexta69/metube`, porta 8082, dados em `appdata/metube`), publicado em `metube.example.com` atrás de uma Application do Access própria, para downloads avulsos de áudio |
| 11/12/2026 | Plex migrado do app nativo do TOS para o container `plex` (`lscr.io/linuxserver/plex`, host network, `/dev/dri` + `group_add`), porque o app nativo deixou de voltar sozinho após quedas |
| 11/12/2026 | Kopia adicionado ao stack (porta 51515): snapshot diário de appdata e Obsidian com dump do Postgres e dos SQLite, repositório no HDD, réplicas para nuvem e computador da rede |
