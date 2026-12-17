#!/usr/bin/env bash
# Destruye todo. Uso: destroy.sh local | shared | cloud
source "$(dirname "$0")/lib.sh" "$([ "${1:-}" = shared ] && echo shared || echo local)"
case "${1:-}" in
  local | shared) d rm -f -v "$CLUSTER_NAME" ;;
  cloud) terraform -chdir="$ROOT/infra" destroy ;;  # Terraform pide confirmación
  *) echo "Uso: destroy.sh local|shared|cloud" >&2; exit 1 ;;
esac
