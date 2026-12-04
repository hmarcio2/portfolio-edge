#!/usr/bin/env bash
# Primeira instalação, depois de preparar-vps.sh. Duas etapas, para trocar a senha do Umami antes de expor o painel.
#
#   sudo bash scripts/instalar.sh analytics   gera as senhas, sobe o Umami (só local) e agenda o backup
#   sudo bash scripts/instalar.sh caddy       pergunta domínio e senha do dev, e publica tudo com HTTPS
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "rode com sudo"; exit 1; }
etapa=${1:-}
origem=$(cd "$(dirname "$0")/.." && pwd)
destino=/opt/edge

# o usuário deploy precisa ler o repositório; /home de outro usuário costuma ser fechado
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cp -r "$origem/." "$temp/"
chmod -R a+rX "$temp"

como_deploy() { sudo -u deploy -H "$@"; }

case $etapa in
analytics)
	if [[ ! -f $destino/analytics/.env ]]; then
		(
			umask 077
			{
				echo "POSTGRES_PASSWORD=$(openssl rand -hex 24)"
				echo "APP_SECRET=$(openssl rand -hex 32)"
				echo "TWO_FACTOR_ENCRYPTION_KEY=$(openssl rand -hex 32)"
			} > "$destino/analytics/.env"
		)
		chown deploy:deploy "$destino/analytics/.env"
	fi
	como_deploy bash "$temp/scripts/aplicar.sh" analytics

	tr -d '\r' < "$origem/scripts/backup-analytics.sh" > /usr/local/bin/backup-analytics
	chmod 755 /usr/local/bin/backup-analytics
	echo "17 3 * * * root /usr/local/bin/backup-analytics" > /etc/cron.d/backup-analytics

	cat <<-'FIM'

		Umami no ar, só na própria VPS. AGORA, antes de publicar o painel:
		  1. No seu computador:  ssh -L 3010:127.0.0.1:3010 vps
		  2. Abra http://localhost:3010 (usuário admin, senha umami) e TROQUE A SENHA.
		  3. Depois:             sudo bash scripts/instalar.sh caddy
	FIM
	;;
caddy)
	if [[ ! -f $destino/.env ]]; then
		read -rp "Domínio (sem www): " dominio
		read -rp "Usuário do site de desenvolvimento [dev]: " usuario
		read -rsp "Senha do site de desenvolvimento: " senha; echo
		read -rsp "Repita a senha: " senha2; echo
		[[ -n $senha && $senha == "$senha2" ]] || { echo "senhas vazias ou diferentes"; exit 1; }
		# a senha vai por stdin (não aparece na lista de processos nem no histórico)
		hash=$(printf '%s\n' "$senha" | docker run --rm -i caddy:2 caddy hash-password | tr -d '\r')
		unset senha senha2
		[[ $hash == \$2* ]] || { echo "não consegui gerar o hash"; exit 1; }
		(
			umask 077
			printf "DOMAIN=%s\nDEV_USER=%s\nDEV_PASSWORD_HASH='%s'\n" "$dominio" "${usuario:-dev}" "$hash" > "$destino/.env"
		)
		chown deploy:deploy "$destino/.env"
	fi
	como_deploy bash "$temp/scripts/aplicar.sh" caddy
	echo
	echo "Caddy no ar. Os certificados saem em instantes: docker logs -f edge-caddy"
	echo "O site responde 404 até o primeiro deploy do GitHub."
	;;
*)
	echo "uso: sudo bash scripts/instalar.sh <analytics|caddy>"
	exit 1
	;;
esac
