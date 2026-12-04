#!/usr/bin/env bash
# Backup diário do banco do Umami (agendado por instalar.sh). Guarda 14 dias em /opt/backups.
# Fica no mesmo disco da VPS: baixe cópias de vez em quando.
#
# Restaurar (com o umami parado e o banco vazio):
#   gunzip -c umami-AAAA-MM-DD.sql.gz | docker compose --project-directory /opt/edge/analytics exec -T db psql -U umami umami
set -euo pipefail
umask 077

pasta=/opt/backups
arquivo="$pasta/umami-$(date +%F).sql.gz"
mkdir -p "$pasta"
docker compose --project-directory /opt/edge/analytics exec -T db pg_dump -U umami umami | gzip > "$arquivo.parcial"
mv "$arquivo.parcial" "$arquivo"
find "$pasta" -name 'umami-*.sql.gz' -mtime +14 -delete
