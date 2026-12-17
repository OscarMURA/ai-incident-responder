#!/usr/bin/env bash
# Destruye todo. Uso: destroy.sh local | destroy.sh cloud
source "$(dirname "$0")/lib.sh" local
case "${1:-}" in
  local) docker rm -f -v "$CLUSTER_NAME" ;;
  cloud) terraform -chdir="$ROOT/infra" destroy ;;  # Terraform pide confirmación
  *) echo "Uso: destroy.sh local|cloud" >&2; exit 1 ;;
esac
