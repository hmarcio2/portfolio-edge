#!/usr/bin/env bash
# Aplica a configuração desta cópia do repositório em /opt/edge. Usado pelo deploy do GitHub e por instalar.sh.
# Se o Caddy já está no ar, a configuração nova é validada ANTES de substituir a atual.
#
#   bash scripts/aplicar.sh [analytics|caddy|tudo]
set -euo pipefail

alvo=${1:-tudo}
origem=$(cd "$(dirname "$0")/.." && pwd)
destino=${EDGE_DIR:-/opt/edge}

copiar() { # <arquivo> <destino>: sem CRLF e legível pelo contêiner
	tr -d '\r' < "$1" > "$2"
	chmod 644 "$2"
}

aplicar_analytics() {
	mkdir -p "$destino/analytics"
	copiar "$origem/analytics/compose.yml" "$destino/analytics/compose.yml"
	[[ -f "$destino/analytics/.env" ]] || { echo "Falta $destino/analytics/.env (rode instalar.sh na VPS)"; exit 1; }
	(cd "$destino/analytics" && docker compose up -d --wait --wait-timeout 300 --remove-orphans)
}

aplicar_caddy() {
	[[ -f "$destino/.env" ]] || { echo "Falta $destino/.env (rode instalar.sh na VPS)"; exit 1; }
	mkdir -p "$destino/estaticos" "$destino/sites" "$destino/routes"

	if docker ps --format '{{.Names}}' | grep -qx edge-caddy; then
		novo=$(mktemp -d)
		trap 'rm -rf "$novo"' EXIT
		mkdir -p "$novo/estaticos" "$novo/sites" "$novo/routes"
		copiar "$origem/Caddyfile" "$novo/Caddyfile"
		for f in "$origem"/estaticos/*.caddy; do copiar "$f" "$novo/estaticos/$(basename "$f")"; done
		# trechos instalados pelos projetos continuam valendo
		cp "$destino"/sites/*.caddy "$novo/sites/" 2>/dev/null || true
		cp "$destino"/routes/*.caddy "$novo/routes/" 2>/dev/null || true
		chmod -R a+rX "$novo"
		# valida num contêiner descartável com a mesma imagem e as mesmas variáveis do Caddy no ar.
		# (copiar para dentro do edge-caddy deixava arquivos que ele, sem capabilities, não conseguia apagar)
		variaveis=$(mktemp)
		trap 'rm -rf "$novo" "$variaveis"' EXIT
		docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' edge-caddy | grep -E '^(DOMAIN|DEV_USER|DEV_PASSWORD_HASH)=' > "$variaveis"
		docker run --rm --network none --env-file "$variaveis" -v "$novo:/etc/caddy:ro" \
			"$(docker inspect -f '{{.Config.Image}}' edge-caddy)" \
			caddy validate --adapter caddyfile --config /etc/caddy/Caddyfile
	fi

	copiar "$origem/compose.yml" "$destino/compose.yml"
	copiar "$origem/Caddyfile" "$destino/Caddyfile"
	rm -f "$destino"/estaticos/*.caddy
	for f in "$origem"/estaticos/*.caddy; do copiar "$f" "$destino/estaticos/$(basename "$f")"; done

	(cd "$destino" && docker compose up -d --wait)
	docker exec edge-caddy caddy reload --adapter caddyfile --config /etc/caddy/Caddyfile

	# a central de monitoramento refaz a lista de sites que ela checa. Se falhar, a borda já está no ar: só avisa.
	local central=${CENTRAL_DIR:-/opt/apps/central}
	if [[ -f $central/scripts/sites.sh ]]; then
		CENTRAL_DIR=$central EDGE_SITES=$destino/sites bash "$central/scripts/sites.sh" atualizar ||
			echo "Aviso: a central não atualizou a lista de sites; refaça o deploy dela."
	fi
}

case $alvo in
analytics) aplicar_analytics ;;
caddy) aplicar_caddy ;;
tudo) aplicar_analytics; aplicar_caddy ;;
*) echo "uso: aplicar.sh [analytics|caddy|tudo]"; exit 1 ;;
esac
