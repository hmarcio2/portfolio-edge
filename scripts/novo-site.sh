#!/usr/bin/env bash
# Cria o trecho do Caddy de um novo site estático (landing page, página de captura etc.). Rode no seu computador,
# dentro do repositório portfolio-edge, e publique com commit + push em prod.
#
#   bash scripts/novo-site.sh <nome> <domínio>
#   bash scripts/novo-site.sh oferta oferta.exemplo.com
set -euo pipefail

nome=${1:-} dominio=${2:-}
[[ $nome =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "nome: só letras minúsculas, números e hífens"; exit 1; }
[[ $dominio =~ ^[a-z0-9.-]+\.[a-z]{2,}$ ]] || { echo "domínio inválido"; exit 1; }
arquivo="$(cd "$(dirname "$0")/.." && pwd)/estaticos/$nome.caddy"
[[ ! -e $arquivo ]] || { echo "já existe: $arquivo"; exit 1; }

cat > "$arquivo" <<FIM
# $nome: $dominio (branch prod) e dev.$dominio (branch develop, com senha).
$dominio {
	import seguranca
	encode zstd gzip
	import analytics
	handle {
		import estatico $nome prod
	}
}

dev.$dominio {
	import seguranca
	header X-Robots-Tag "noindex, nofollow"
	encode zstd gzip
	basic_auth {
		{\$DEV_USER} {\$DEV_PASSWORD_HASH}
	}
	import estatico $nome dev
}
FIM

echo "Criado: $arquivo"
echo "Falta: DNS A/AAAA de $dominio e dev.$dominio; modelos/deploy-site.yml no repositório do site; cadastrar o site no Umami."
