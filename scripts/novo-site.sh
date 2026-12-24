#!/usr/bin/env bash
# Cria o trecho do Caddy de um site estático novo (site de cliente, landing page, página de captura).
# Rode no seu computador, dentro do repositório portfolio-edge, e publique com commit + push em prod.
#
#   bash scripts/novo-site.sh <nome>              só a prévia:  <nome>.<seu domínio>   (branch develop)
#   bash scripts/novo-site.sh <nome> <domínio>    prévia + produção em <domínio> e www  (branch prod)
#
# Rodar de novo com o domínio, quando o cliente tiver um, troca o arquivo (a prévia continua igual).
#   bash scripts/novo-site.sh betotica
#   bash scripts/novo-site.sh betotica betotica.com.br
set -euo pipefail

nome=${1:-} dominio=${2:-}
[[ $nome =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "nome: só letras minúsculas, números e hífens"; exit 1; }
[[ -z $dominio || $dominio =~ ^[a-z0-9.-]+\.[a-z]{2,}$ ]] || { echo "domínio inválido (sem https:// e sem www)"; exit 1; }
[[ $dominio != www.* ]] || { echo "informe o domínio sem www (o www é criado junto)"; exit 1; }
arquivo="$(cd "$(dirname "$0")/.." && pwd)/estaticos/$nome.caddy"
case $nome in
portfolio | www | dev | stats | painel | monitor) echo "o nome '$nome' é reservado (já é um subdomínio da borda)"; exit 1 ;;
esac

{
	echo "# $nome: prévia em $nome.{\$DOMAIN} (branch develop, fora dos buscadores)."
	[[ -z $dominio ]] || echo "# Produção em $dominio e www.$dominio (branch prod)."
	echo "$nome.{\$DOMAIN} {"
	echo "	import previa $nome"
	echo "}"
	if [[ -n $dominio ]]; then
		cat <<FIM

$dominio {
	import seguranca
	encode zstd gzip
	import analytics
	handle {
		import estatico $nome prod
	}
}

www.$dominio {
	redir https://$dominio{uri} permanent
}
FIM
	fi
} > "$arquivo"

echo "Criado: $arquivo"
echo "Próximos passos:"
echo "  1. commit + push em develop e depois em prod deste repositório (o deploy aplica no Caddy)"
if [[ -n $dominio ]]; then
	echo "  2. no DNS do cliente: registros A (e AAAA, se houver) de $dominio e www.$dominio para a VPS"
else
	echo "  2. DNS: nada, se o registro curinga *.<seu domínio> já aponta para a VPS"
fi
echo "  3. no repositório do site: modelos/deploy-site.yml em .github/workflows/deploy.yml (site: $nome)"
echo "  4. cadastre o site no painel (painel.<seu domínio>), que também cria o site no Umami"
