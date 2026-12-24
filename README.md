# portfolio-edge

Infraestrutura da VPS: **Caddy** (HTTPS automático) servindo os sites estáticos, **Umami** para o monitoramento de
acessos de todos eles e o deploy pelo GitHub Actions.

```
GitHub ── push develop ──► dev.<domínio>   (com senha, fora dos buscadores)
       └─ push prod ─────► <domínio>       (público)

internet ─► Caddy :80/:443 ─┬─ <domínio>          /srv/sites/portfolio/prod/current   (arquivos)
                            ├─ dev.<domínio>      /srv/sites/portfolio/dev/current
                            ├─ <site>.<domínio>   /srv/sites/<site>/dev/current       (prévia de cliente)
                            ├─ domínio do cliente /srv/sites/<site>/prod/current
                            ├─ */_m/*             Umami (só o script e a coleta)
                            ├─ stats.<domínio>    Umami (painel) ─► PostgreSQL
                            ├─ painel.<domínio>   painel-sites (KPIs, SEO, relatórios; com senha)
                            └─ sites/*.caddy e routes/*.caddy  (projetos em contêiner)
```

| Pasta | O que é |
|---|---|
| `estaticos/*.caddy` | um arquivo por site estático |
| `analytics/` | Umami + PostgreSQL |
| `scripts/` | preparo da VPS, instalação, publicação atômica (`site-release`), backup, novo site |
| `modelos/` | workflow e trecho de monitoramento para um site novo |
| `sites/`, `routes/` | preenchidas pelo deploy dos projetos em contêiner (não versionadas) |

## Primeira implantação

Os comandos marcados **(PC)** são no PowerShell; **(VPS)**, depois de `ssh vps`.

### 1. DNS
No painel do domínio, registros `A` para `@`, `www`, `dev` e `stats` apontando para o IPv4 da VPS. Se houver
registro `AAAA`, ele precisa ser o IPv6 **desta** VPS em todos os nomes (ou apague os `AAAA`).

### 2. Chaves exclusivas do GitHub **(PC)**
Quando pedir passphrase, só aperte Enter (o GitHub não digita senha).

```powershell
ssh-keygen -t ed25519 -C github-web -f $HOME\.ssh\gha_web
```
```powershell
ssh-keygen -t ed25519 -C github-deploy -f $HOME\.ssh\gha_deploy
```
```powershell
scp $HOME\.ssh\gha_web.pub $HOME\.ssh\gha_deploy.pub vps:
```

### 3. Preparar a VPS **(VPS)**

```bash
git clone -b prod https://github.com/hmarcio2/portfolio-edge.git
cd portfolio-edge
sudo bash scripts/preparar-vps.sh ~/gha_web.pub ~/gha_deploy.pub
sudo bash scripts/instalar.sh analytics
```

### 4. Trocar a senha do Umami (antes de publicar o painel)
**(PC)**, deixando a janela aberta, abra `http://localhost:3010`, entre com `admin` / `umami` e troque a senha.

```powershell
ssh -L 3010:127.0.0.1:3010 vps
```

No painel: *Settings > Websites > Add website* (nome e domínio) e copie o **Website ID**.

### 5. Publicar o Caddy **(VPS)**

```bash
sudo bash scripts/instalar.sh caddy
```

Confira se não há erro de certificado (Ctrl+C sai):

```bash
sudo docker logs -f edge-caddy
```

### 6. Ligar o deploy automático **(PC)**, nesta pasta
Troque `IP-DA-VPS` (o mesmo `HostName` do `~/.ssh/config`).

```powershell
.\scripts\configurar-github.ps1 -Repo hmarcio2/portfolio-site -Usuario web -Chave $HOME\.ssh\gha_web -VpsHost IP-DA-VPS
```
```powershell
.\scripts\configurar-github.ps1 -Repo hmarcio2/portfolio-edge -Usuario deploy -Chave $HOME\.ssh\gha_deploy -VpsHost IP-DA-VPS
```
```powershell
gh variable set ANALYTICS_WEBSITE_ID -R hmarcio2/portfolio-site --body "WEBSITE-ID"
```
```powershell
gh variable set DEPLOY_ENABLED -R hmarcio2/portfolio-edge --body true
```
```powershell
gh variable set DEPLOY_ENABLED -R hmarcio2/portfolio-site --body true
```

### 7. Primeiro deploy do portfólio **(PC)**

```powershell
gh workflow run deploy.yml -R hmarcio2/portfolio-site --ref develop
```
```powershell
gh workflow run deploy.yml -R hmarcio2/portfolio-site --ref prod
```

## Dia a dia

1. Trabalhe em `develop` e faça push: aparece em `dev.<domínio>`.
2. Aprovado? Promova para `prod`:

```powershell
git switch prod; git merge --ff-only develop; git push; git switch develop
```

Voltar uma publicação **(VPS)**:

```bash
sudo -u web site-release listar portfolio prod
sudo -u web site-release reverter portfolio prod
```

A reversão vale até o próximo deploy; corrija também no Git (`git revert`).

## Um site novo (cliente, landing page, página de captura...)

Cada site tem um nome curto (`betotica`) e passa por duas fases:

| Fase | Endereço | Branch | Quem vê |
|---|---|---|---|
| Prévia | `<nome>.<seu domínio>` | `develop` | qualquer pessoa com o link; fora dos buscadores (`noindex`) |
| Produção | domínio do cliente (e `www`) | `prod` | público, indexado |

**Uma vez só:** no DNS do seu domínio, um registro `A` curinga `*` apontando para o IPv4 da VPS (e `AAAA` curinga
para o IPv6, se usar). Com ele, cada prévia nova funciona sem mexer no DNS. Os nomes `www`, `dev`, `stats` e
`painel` continuam com os registros próprios.

1. Neste repositório: `bash scripts/novo-site.sh betotica`, commit e push em `develop` e depois em `prod`.
2. No repositório do site: copie `modelos/deploy-site.yml` para `.github/workflows/deploy.yml` (troque
   `NOME-DO-SITE` e a pasta), crie `develop` e `prod`, rode `configurar-github.ps1` (usuário `web`) e ligue
   `DEPLOY_ENABLED`. O push em `develop` publica a prévia.
3. Cadastre o site no painel (`painel.<seu domínio>`, repositório `painel-sites`): ele cria o site no Umami e
   mostra o Website ID para colar no site.
4. Quando o cliente tiver domínio: `bash scripts/novo-site.sh betotica betotica.com.br`, push, registros `A` do
   domínio e do `www` no DNS do cliente, e push em `prod` no repositório do site.

O Caddy conta pedidos, falhas e tempo por site em `http://edge-caddy:9180/metrics`, só dentro do Docker. A central de
monitoramento lê esses números pela rede interna `edge-metricas`, que o `compose.yml` daqui cria.

Nomes reservados: `portfolio`, `www`, `dev`, `stats`, `painel`, `monitor`.

Um site estático não recebe formulários sozinho: a página de captura precisa de um serviço para guardar os contatos
(uma API sua ou de terceiros) e de um aviso de privacidade (LGPD).

## Monitoramento: o que dá para ver
Visitantes e páginas, origem (referrer) e campanhas UTM, dispositivo, navegador, sistema, país e cidade, eventos de
clique e formulário, funis, metas, jornadas e retenção. Sem cookies. Bloqueadores de anúncio e visitantes sem
JavaScript não são contados, então os números são um piso. Disponibilidade, erros e uso de disco da VPS **não** são
cobertos pelo Umami.

Backup: diário às 03:17 em `/opt/backups` (14 dias), no mesmo disco da VPS; copie para fora de tempos em tempos.

## Projetos em contêiner (depois)
Continuam usando a rede `edge`: cada deploy instala o seu trecho em `/opt/edge/sites` (subdomínio) ou
`/opt/edge/routes` (rota do domínio principal) e recarrega o Caddy. Usuário: `deploy`.

## Segurança
- Só o Caddy publica portas na internet; o Umami escuta apenas em `127.0.0.1` além da rede interna.
- Chaves do CI separadas e sem senha de login: `web` não usa Docker; `deploy` está no grupo `docker` (equivale a
  root), por isso a chave dele fica só no repositório da borda e nos de projetos em contêiner.
- Quem tiver permissão de push nesses repositórios controla o que a VPS publica: mantenha 2FA na conta do GitHub.
