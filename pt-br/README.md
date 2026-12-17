# Homelab em NAS TerraMaster com Docker Compose

🇺🇸 [English version](../README.md)

Setup do meu servidor doméstico: mídia (filmes, séries, música), descoberta musical, estatísticas de escuta e sincronização de arquivos, tudo num **único Docker Compose** e acessível de fora **sem abrir nenhuma porta no roteador**, via Cloudflare Tunnel.

> Esta é uma versão sanitizada. Domínio, hostnames, tokens, usuários, senhas e IDs foram trocados por placeholders. Antes de usar, ajuste caminhos, `PUID`/`PGID`, fuso e domínio ao seu ambiente.

## Hardware

- **NAS**: TerraMaster F2-424 (Intel N95, 8 GB de RAM), sistema TOS 7
- **SSD** para configurações (`appdata`) e música; **HDDs** para mídia grande
- **Notebook Windows** com GPU, na rede local, rodando o worker do AudioMuse-AI (a análise de áudio é pesada demais para o N95)

## O que roda

| Área | Serviços |
|---|---|
| Downloads | Gluetun (ProtonVPN com port forwarding), qBittorrent, cross-seed |
| Servidor de mídia | Plex (com transcodificação por hardware via Quick Sync) |
| Automação de mídia | Prowlarr, Sonarr, Radarr, Bazarr, Seerr, Agregarr |
| Música | Navidrome, Octo-fiesta (proxy Subsonic com downloads), Digarr, Rewind (retrospectiva das escutas do Navidrome), AudioMuse-AI (+ Postgres e Redis) |
| Scrobbles | multi-scrobbler (hub) e Koito (estatísticas e retrospectiva) |
| Utilitários | MeTube (interface web do yt-dlp para downloads avulsos de vídeo e áudio) |
| Sincronização | Syncthing |
| Backup | Kopia (criptografado, com réplicas via rclone) |
| Acesso externo | cloudflared |

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| [STACK.md](STACK.md) | Documentação completa: arquitetura, rede, cada serviço, fluxos, operação, solução de problemas e backup |
| [docker-compose.yml](docker-compose.yml) | Serviços ativos |
| [docker-compose.inativos.yml](docker-compose.inativos.yml) | Serviços e trechos desativados, guardados como referência |
| [env.example](env.example) | Modelo do `.env` (só nomes de variáveis) |
| [digarr.env.example](digarr.env.example) | Modelo do `env_file` do Digarr |
| [koito/](koito/) | Guia do Koito + multi-scrobbler, configs do multi-scrobbler e um script para corrigir exports do ListenBrainz |
| [scripts/vigiar-gluetun.sh](scripts/vigiar-gluetun.sh) | Religa qBittorrent e cross-seed quando o Gluetun reinicia (cron a cada 30 min, ver STACK.md 5.1) |

## Decisões principais

- **Um stack só, uma rede Docker.** Os containers se acham pelo nome, e o Cloudflare Tunnel aponta para `http://<container>:<porta-interna>`, nunca para um IP. Trocar de hardware não exige mexer nas rotas.
- **Cloudflare Access** com OTP por e-mail na frente de todas as interfaces administrativas. Serviços usados por apps clientes (Navidrome e Octo-fiesta, via API Subsonic) ficam sem Access, porque esses apps não passam pelo OTP; eles dependem só da autenticação própria. Um Service Token é a alternativa quando o app permite enviar cabeçalhos.
- **Segredos fora do compose**: `.env`, `digarr.env` e o `config.json` do multi-scrobbler, que lê tudo do ambiente via `[[MS_*]]`.
- **Usuário não-root** (`PUID`/`PGID`) em todo container que aceita.
- **Mesmo caminho `/data`** no qBittorrent, *arrs e cross-seed, para permitir hardlinks.
- **Worker do AudioMuse fora do NAS**: Postgres e Redis ficam publicados só na rede local para o worker do notebook se conectar. Essas portas não passam pelo túnel.
- **Scrobbles centralizados**: Spotify e Navidrome mandam para o multi-scrobbler, que repassa para Koito, ListenBrainz e Last.fm.

## Como usar

```sh
cp env.example .env                 # preencha os valores
cp digarr.env.example digarr.env    # idem (coloque no caminho do env_file)
docker compose config --quiet       # valida; não pode avisar variável vazia
docker compose up -d
```

Depois, no painel da Cloudflare (Zero Trust → Networks → Tunnels), crie as rotas `<serviço>.example.com → http://<container>:<porta>` listadas em [STACK.md](STACK.md#43-hostnames), trocando `example.com` pelo seu domínio, e as Applications do Access com sua própria policy de e-mail.

Os caminhos `/Volume1`, `/Volume2` e `/Volume3/ssd` são os volumes do TOS. Em outro sistema, troque pelos seus.

## Aviso

Configuração pessoal, compartilhada como referência. Use por sua conta e respeite as leis de direitos autorais do seu país.
