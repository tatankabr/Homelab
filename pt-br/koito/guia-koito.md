# Koito + multi-scrobbler no stack (dez/2026)

> Este guia registra a implantação em duas etapas: primeiro com o ListenBrainz como fonte (seções 1 a 6) e depois com tudo centralizado no multi-scrobbler (seção "Plano: tudo centralizado"), que é o arranjo em uso. O compose principal já traz a versão final.

Versões conferidas em 04/12/2026: Koito v0.3.2 (`gabehf/koito:latest`), multi-scrobbler 0.21.4.

## Como fica o fluxo

```
Spotify ───┐
           ├──> ListenBrainz ──(multi-scrobbler lê)──> Koito
Navidrome ─┘
Spotify / Navidrome ──> Last.fm   (como já é hoje)
```

- **Nada do que já existe muda.** O Navidrome continua enviando direto ao Last.fm e ao ListenBrainz. O Spotify continua conectado ao Last.fm e ao ListenBrainz.
- O multi-scrobbler tem uma única fonte, a sua conta do ListenBrainz, consultada periodicamente. Ele envia ao Koito tudo o que aparecer lá.
- Por que o ListenBrainz e não o Last.fm: o Koito é compatível com a API do ListenBrainz. As escutas do ListenBrainz trazem os IDs do MusicBrainz quando existem, e o Koito usa esses IDs para casar artista e álbum. Além disso, o ListenBrainz só precisa de um token, sem app nem chave de API.
- A desvantagem: o Koito passa a depender do ListenBrainz. A integração do ListenBrainz com o Spotify consulta o histórico do Spotify periodicamente, então as escutas do Spotify podem chegar com atraso. De vez em quando é preciso reconectar o Spotify em listenbrainz.org/settings/music-services.
- O Koito v0.3 usa SQLite embutido: não precisa de Postgres. **Não** defina `KOITO_DATABASE_URL` (na v0.3+ o container não sobe).

## 1. Arquivos

- [compose-koito.yml](compose-koito.yml): colar dentro de `services:` no `/Volume3/ssd/docker-compose.yml` (sugestão: na seção MÚSICA, depois do AudioMuse).
- [config.json](config.json): copiar para `/Volume3/ssd/appdata/multi-scrobbler/config.json`. Ele não tem segredo: lê tudo do ambiente via `[[NOME]]`.

## 2. Variáveis novas no `/Volume3/ssd/.env` (só nomes)

```
# --- Koito ---
KOITO_DEFAULT_USERNAME=     # [S] só vale no 1º start
KOITO_DEFAULT_PASSWORD=     # [S] só vale no 1º start
KOITO_API_KEY=              # [S] copiar da UI do Koito (passo 4)

# --- multi-scrobbler ---
LISTENBRAINZ_TOKEN=         # [S] listenbrainz.org/settings (User token)
LISTENBRAINZ_USERNAME=
```

## 3. Pastas (no NAS, via SSH)

```sh
mkdir -p /Volume3/ssd/appdata/koito /Volume3/ssd/appdata/multi-scrobbler
chown <PUID>:<PGID> /Volume3/ssd/appdata/multi-scrobbler
```

O Koito roda como root dentro do container (imagem oficial), então a pasta dele não precisa de chown.

## 4. Subir o Koito primeiro

```sh
cd /Volume3/ssd
docker compose up -d koito
docker logs -f koito
```

1. Abra `http://IP_DO_NAS:4110`, aperte `\` (ou o ícone de engrenagem) e faça login com o usuário/senha do `.env`.
2. Em **Settings → API Keys**, copie a chave. Fora de https o botão de copiar não funciona: clique na chave e copie na mão. Cole em `KOITO_API_KEY` no `.env`.

## 5. Subir o multi-scrobbler

```sh
docker compose up -d multi-scrobbler
docker logs -f multi-scrobbler
```

Abra `http://IP_DO_NAS:9078`. Os cards `listenbrainz` (fonte) e `koito` (cliente) devem aparecer em verde. Toque uma música. Quando ela aparecer no ListenBrainz, deve chegar ao Koito em alguns minutos.

## 6. Cloudflare Tunnel + Access (opcional)

Só serve para acessar de fora. Nada externo precisa falar com esses serviços.

| Hostname | Service |
|---|---|
| `koito.example.com` | `http://koito:4110` |
| `scrobbler.example.com` | `http://multi-scrobbler:9078` |

Coloque os dois atrás do Access com OTP, como os outros serviços admin. Se não for publicar o multi-scrobbler, troque o `BASE_URL` no compose para `http://IP_DO_NAS:9078`.

## Se algo der errado

- **Painel do multi-scrobbler vazio**: o `config.json` só é lido no start, então recrie o container (`docker compose up -d --force-recreate multi-scrobbler`). Não passe variáveis `KOITO_*` ao container, porque o MS tenta montar um cliente "por ENV" e falha. Por isso o compose usa `MS_*`. Cada entrada do `config.json` precisa de `configureAs` (`source`/`client`).
- **Login do multi-scrobbler não entra**: com `BASE_URL` em https, o cookie é só https. Entre pelo hostname do túnel, não pelo IP. Para trocar a senha, use `ADMIN_RESET_PW` temporariamente.
- **Import do LB com `cannot unmarshal number ... listened_at`**: rode [fix_lb_floats.py](fix_lb_floats.py) sobre o zip em `import_complete/` e coloque o resultado em `import/`.

- **Escutas não chegam ao Koito**: veja o card `listenbrainz` no painel do multi-scrobbler e `docker logs multi-scrobbler`. Confira se a escuta já aparece em listenbrainz.org.
- **Escutas do Spotify sumiram do ListenBrainz**: reconecte o Spotify em listenbrainz.org/settings/music-services.
- **Koito "latest" quebrou numa atualização**: fixe a tag (`gabehf/koito:v0.3.2`) até sair correção.

## Se o NAS ficar fora do ar

> Vale para o arranjo atual, com o ListenBrainz como fonte. Depois de centralizar tudo no multi-scrobbler, siga o **Plano B** da seção seguinte.

O ListenBrainz continua recebendo as escutas (Spotify e Navidrome mandam direto para ele) mesmo com o NAS desligado. Quando o multi-scrobbler volta, ele busca o histórico recente do ListenBrainz e repassa ao Koito: confirmado em 05/12/2026, quando as escutas de 2 a 4/12 chegaram assim ao Koito.

Limite: na volta ele só busca as **últimas 100 escutas**. Isso foi observado em 05/12/2026: vieram exatamente 100 e o dia 2/12 ficou cortado no meio, com 4 de 9 escutas. A documentação do multi-scrobbler não cita esse número. Na prática, cobre uma queda de umas 6 a 8 horas de escuta. Acima disso, ou na dúvida:

1. Gere um export novo em listenbrainz.org/settings/export.
2. Converta o horário com o [fix_lb_floats.py](fix_lb_floats.py), se o export ainda vier com `listened_at` decimal.
3. No bloco `koito` do compose, defina só o intervalo que faltou, em timestamp Unix: `KOITO_IMPORT_AFTER_UNIX` (início da queda) e `KOITO_IMPORT_BEFORE_UNIX` (momento em que o multi-scrobbler voltou e já recuperou o recente).
4. Coloque o zip em `appdata/koito/import/` e rode `docker compose up -d koito`. Depois do import, remova as duas variáveis.

## Plano: tudo centralizado no multi-scrobbler (dez/2026)

Decisão tomada: desligar os scrobbles diretos e deixar o multi-scrobbler (MS) como único ponto de saída. Aceita-se depender do NAS. O plano B, para quando o NAS cair, está mais abaixo.

```
Spotify ──(app de dev, polling)──┐
                                 ├──> multi-scrobbler ──> Koito + ListenBrainz + Last.fm
Navidrome ──(API ListenBrainz)───┘
```

Arquivo: [config-centralizado.json](config-centralizado.json). Ele substitui o `config.json` atual. A fonte `listenbrainz` **sai** do arquivo: se o MS lesse o ListenBrainz e também escrevesse nele, as escutas entrariam em loop e duplicariam no Koito.

**Nada disso exige reiniciar o Koito.** Só o multi-scrobbler e o Navidrome são recriados.

### Preparação (pode ser feita a qualquer momento)

1. **App do Spotify** (developer.spotify.com → Create app, marcar Web API). O dono precisa ser conta **Premium**, exigência do Spotify desde 09/03/2026. Redirect URI: `https://scrobbler.example.com/callback`.
2. **`.env`**, com variáveis novas (só nomes):
```
SPOTIFY_CLIENT_ID=        # [S]
SPOTIFY_CLIENT_SECRET=    # [S]
MS_NAVIDROME_TOKEN=       # [S] invente (openssl rand -hex 16)
```
   O Last.fm reaproveita a chave de API do Navidrome (`ND_LASTFM_APIKEY`/`ND_LASTFM_SECRET`). A autorização da conta é feita à parte, no painel do MS.
3. **Compose**: no bloco `multi-scrobbler`, acrescente às 4 linhas `MS_*` que já existem:
```yaml
      - MS_SPOTIFY_ID=${SPOTIFY_CLIENT_ID}
      - MS_SPOTIFY_SECRET=${SPOTIFY_CLIENT_SECRET}
      - MS_NAVIDROME_TOKEN=${MS_NAVIDROME_TOKEN}
      - MS_LASTFM_KEY=${ND_LASTFM_APIKEY}
      - MS_LASTFM_SECRET=${ND_LASTFM_SECRET}
```
   Dentro do container, use sempre o prefixo `MS_`. Nomes como `SPOTIFY_*`, `LASTFM_*` ou `KOITO_*` fazem o MS tentar criar componentes "por ENV" e falhar.

   No bloco `navidrome`, acrescente:
```yaml
      ND_LISTENBRAINZ_BASEURL: http://multi-scrobbler:9078/1/
```
   Mantenha `ND_LASTFM_ENABLED`, `ND_LASTFM_APIKEY` e `ND_LASTFM_SECRET`: o Navidrome usa essa chave para buscar informações de artistas, não só para scrobblar.

### Virada (faça num momento em que não estiver ouvindo música)

1. **Desligar o Spotify direto:**
   - Last.fm: last.fm/settings/applications → desconectar o Spotify.
   - ListenBrainz: listenbrainz.org/settings/music-services → Spotify → desativar.
2. **Trocar o config do MS e subir:**
```sh
cp /Volume3/ssd/appdata/multi-scrobbler/config.json /Volume3/ssd/appdata/multi-scrobbler/config.json.bak-lb-source
# copie o config-centralizado.json por cima de config.json
chown <PUID>:<PGID> /Volume3/ssd/appdata/multi-scrobbler/config.json
chmod 600 /Volume3/ssd/appdata/multi-scrobbler/config.json
cd /Volume3/ssd && docker compose up -d --force-recreate multi-scrobbler navidrome
```
3. **Autorizar no painel do MS** (https://scrobbler.example.com): no card **spotify**, use (Re)authenticate. No card **lastfm**, faça o mesmo e aprove o acesso no Last.fm.
4. **Navidrome**, em **Personal**:
   - **Last.fm**: desligue (o MS assume).
   - **ListenBrainz**: desligue e religue usando como token o valor de `MS_NAVIDROME_TOKEN`, não o token real do ListenBrainz.
5. **Testar:** toque uma música no Navidrome e outra no Spotify. No painel do MS, cada uma deve aparecer na fonte certa e ser enviada para `koito`, `listenbrainz` e `lastfm`. Confira nos três.
6. **Backlog do Spotify** (`scrobbleBacklog: true`): ligado desde o início, já que o Spotify estava sem uso havia dias. Ele recupera as escutas do Spotify depois de uma queda. Na primeira autorização, confira no painel se alguma escuta antiga do Spotify foi reenviada. Se foi, é um caso isolado e pode ser apagado à mão.

**Voltar atrás:** restaure `config.json.bak-lb-source`, remova `ND_LISTENBRAINZ_BASEURL`, recrie MS e Navidrome, religue Last.fm e ListenBrainz no Navidrome com os tokens reais e reconecte o Spotify no Last.fm e no ListenBrainz.

### Qobuz

Não precisa de nada. O Qobuz é usado só como fonte de download do Octo-fiesta, e tudo o que é ouvido toca pelo Navidrome, que já passa pelo multi-scrobbler.

### Plano B: NAS fora do ar

O Navidrome cai junto, então só o Spotify importa.

1. Reconecte o Spotify direto no Last.fm (last.fm/settings/applications) e, se quiser, no ListenBrainz (music-services).
2. Quando o NAS voltar, **desconecte de novo** o Spotify no Last.fm e no ListenBrainz antes de ouvir mais.
3. O MS, com `scrobbleBacklog: true`, busca o histórico recente do Spotify (até cerca de 50 músicas) e repassa. O próprio MS diz que remove duplicatas do que já tinha registrado, mas o que foi direto ao Last.fm e ao ListenBrainz durante a queda pode aparecer em dobro lá. O Koito só recebe pelo MS, então não duplica.
4. Queda longa (mais de ~50 músicas no Spotify): para o Koito, faça um export do Last.fm ou do ListenBrainz cobrindo só o intervalo e importe com `KOITO_IMPORT_AFTER_UNIX`/`KOITO_IMPORT_BEFORE_UNIX` (ver seção "Se o NAS ficar fora do ar").

## Alternativa futura: só Navidrome, sem multi-scrobbler

Se o Spotify sair de cena, dá para tirar o multi-scrobbler e o ListenBrainz do caminho do Koito:

```
Navidrome ──(API ListenBrainz)──> Koito ──(relay)──> ListenBrainz
Navidrome ──> Last.fm   (nativo, inalterado)
```

1. **Koito** (compose, bloco `koito`):
```yaml
      - KOITO_ENABLE_LBZ_RELAY=true
      - KOITO_LBZ_RELAY_URL=https://api.listenbrainz.org/1
      - KOITO_LBZ_RELAY_TOKEN=${LISTENBRAINZ_TOKEN}
```
2. **Navidrome** (compose, bloco `navidrome`):
```yaml
      ND_LISTENBRAINZ_BASEURL: http://koito:4110/apis/listenbrainz/1/
```
3. `docker compose up -d koito navidrome`.
4. No Navidrome: **Personal → ListenBrainz**, desligue e religue usando como token a **API key do Koito**, e não o token do ListenBrainz.
5. Toque uma música e confira se ela aparece no Koito e no listenbrainz.org.
6. Se tudo funcionar: remova o bloco `multi-scrobbler` do compose e rode `docker compose up -d --remove-orphans`.

Prós: menos um container, e o Koito recebe na hora, sem depender do ListenBrainz. Contras: o ListenBrainz passa a depender do Koito, que o próprio projeto chama de "instável". O Navidrome guarda numa fila interna os scrobbles que falham e reenvia depois, o que reduz o risco quando o Koito cai, mas não confirmei como isso se comporta com o relay.

Não testado ainda: confirme no passo 4 se o Navidrome aceita o token, porque ele valida o token no próprio Koito.

## Importar histórico (opcional)

Na primeira execução, o multi-scrobbler só envia as escutas recentes. Para trazer o passado, o Koito importa sozinho os arquivos colocados em `/Volume3/ssd/appdata/koito/import/` ao reiniciar. Use o export `.zip` de listenbrainz.org/settings/export, com `listenbrainz` no nome do arquivo.

Dá para limitar o período com `KOITO_IMPORT_AFTER_UNIX` / `KOITO_IMPORT_BEFORE_UNIX`. No N95, vale usar `KOITO_THROTTLE_IMPORTS_MS=50` para o import não pesar.

## Fontes

- Koito: docs no repositório gabehf/Koito (`docs/src/content/docs/…`: installation, configuration, importing)
- multi-scrobbler: https://foxxmd.github.io/multi-scrobbler/installation/ , https://multi-scrobbler.netlify.app/configuration/clients/koito/ , exemplo `config/listenbrainz.json.example` do repositório
