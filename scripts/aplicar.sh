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
		docker exec edge-caddy rm -rf /tmp/novo
		docker cp "$novo/." edge-caddy:/tmp/novo
		docker exec edge-caddy caddy validate --adapter caddyfile --config /tmp/novo/Caddyfile
	fi

	copiar "$origem/compose.yml" "$destino/compose.yml"
	copiar "$origem/Caddyfile" "$destino/Caddyfile"
	rm -f "$destino"/estaticos/*.caddy
	for f in "$origem"/estaticos/*.caddy; do copiar "$f" "$destino/estaticos/$(basename "$f")"; done

	(cd "$destino" && docker compose up -d --wait)
	docker exec edge-caddy caddy reload --adapter caddyfile --config /etc/caddy/Caddyfile
}

case $alvo in
analytics) aplicar_analytics ;;
caddy) aplicar_caddy ;;
tudo) aplicar_analytics; aplicar_caddy ;;
*) echo "uso: aplicar.sh [analytics|caddy|tudo]"; exit 1 ;;
esac
