#!/usr/bin/env bash
# Prepara a VPS Ubuntu (uma vez; pode rodar de novo sem estragar nada).
#
#   sudo bash scripts/preparar-vps.sh <chave-web.pub> <chave-deploy.pub>
#
# Cria dois usuários sem senha, acessados só pelas chaves do GitHub Actions:
#   web     publica sites estáticos (escreve apenas em /srv/sites, sem Docker)
#   deploy  atualiza a borda e os projetos em contêiner (grupo docker, que equivale a root)
set -euo pipefail

erro() { echo "ERRO: $*" >&2; exit 1; }
passo() { echo; echo "==> $*"; }

[[ $EUID -eq 0 ]] || erro "rode com sudo"
[[ $# -eq 2 ]] || erro "uso: sudo bash scripts/preparar-vps.sh <chave-web.pub> <chave-deploy.pub>"
for f in "$@"; do
	[[ -f $f ]] || erro "arquivo não encontrado: $f"
	grep -q '^ssh-' "$f" || erro "$f não parece uma chave PÚBLICA"
done
chave_web=$1 chave_deploy=$2
repo=$(cd "$(dirname "$0")/.." && pwd)

passo "Pacotes"
apt-get update -qq
apt-get install -y -qq rsync openssl curl
if ! command -v docker >/dev/null; then
	apt-get install -y -qq docker.io docker-compose-v2
	systemctl enable --now docker
fi
docker compose version >/dev/null || erro "falta o Docker Compose v2 (instale docker-compose-v2 ou docker-compose-plugin)"

passo "Portas 80 e 443"
ocupadas=$(ss -tlnpH '( sport = :80 or sport = :443 )' || true)
if [[ -n $ocupadas ]] && ! docker ps --format '{{.Names}}' | grep -qx edge-caddy; then
	echo "$ocupadas"
	erro "outro serviço usa a porta 80/443 (ex.: Traefik, nginx, Apache de um template). Pare-o e rode de novo."
fi

passo "Usuários"
criar_usuario() { # <nome> <chave.pub>
	id "$1" >/dev/null 2>&1 || adduser --disabled-password --gecos "" "$1"
	local casa
	casa=$(getent passwd "$1" | cut -d: -f6)
	install -d -m 700 -o "$1" -g "$1" "$casa/.ssh"
	# "restrict": a chave executa comandos, mas sem terminal nem encaminhamento de portas
	printf 'restrict %s\n' "$(tr -d '\r' < "$2" | head -n 1)" > "$casa/.ssh/authorized_keys"
	chown "$1:$1" "$casa/.ssh/authorized_keys"
	chmod 600 "$casa/.ssh/authorized_keys"
}
criar_usuario web "$chave_web"
criar_usuario deploy "$chave_deploy"
usermod -aG docker deploy

passo "Pastas"
install -d -m 755 -o web -g web /srv/sites
install -d -m 755 -o deploy -g deploy /opt/edge /opt/edge/estaticos /opt/edge/sites /opt/edge/routes /opt/edge/analytics /opt/apps
install -d -m 700 /opt/backups
tr -d '\r' < "$repo/scripts/site-release" > /usr/local/bin/site-release
chmod 755 /usr/local/bin/site-release

passo "Rede Docker 'edge' (com IPv6)"
if docker network inspect edge >/dev/null 2>&1; then
	[[ $(docker network inspect edge -f '{{.EnableIPv6}}') == true ]] ||
		echo "AVISO: a rede edge existe sem IPv6; visitantes IPv6 apareceriam com o IP interno do Docker."
else
	docker network create --ipv6 edge >/dev/null
fi

passo "Firewall"
if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
	ufw allow 80,443/tcp >/dev/null
	ufw allow 443/udp >/dev/null
else
	echo "ufw inativo; nada alterado"
fi

passo "SSH"
permitidos=$(sshd -T 2>/dev/null | awk '$1 == "allowusers" {print $2}' | tr '\n' ' ')
if [[ -n $permitidos ]]; then
	for u in web deploy; do
		grep -qw "$u" <<< "$permitidos" ||
			echo "AVISO: o SSH tem AllowUsers ($permitidos) sem '$u'. Acrescente-o em /etc/ssh/sshd_config.d/ e recarregue o ssh."
	done
fi

passo "Endereços da máquina (confira com os registros A e AAAA do DNS)"
ip -brief address show scope global | grep -Ev '^(docker|br-|veth)' || true

echo
echo "Pronto. Próximo passo: sudo bash scripts/instalar.sh analytics"
