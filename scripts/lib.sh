# Funciones comunes. Destino:
#   local   k3s en Docker en tu equipo
#   shared  k3s en Docker en una VM que ya tiene otras cosas (no toca su sistema)
#   ssh     k3s instalado en una VM dedicada (la de Terraform)
#   vm      lo mismo, ejecutado dentro de la VM
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# .env solo completa lo que no venga ya del entorno: `LLM_MODE=mock scripts/deploy.sh` manda.
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r name value || [ -n "$name" ]; do
    [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    if [ -z "${!name:-}" ]; then
      value="${value%$'\r'}"; value="${value#[\"\']}"; value="${value%[\"\']}"
      export "$name=$value"
    fi
  done < "$ROOT/.env"
fi
TARGET="${1:-${TARGET:-local}}"
CLUSTER_NAME="${CLUSTER_NAME:-k3s-incident}"

vm_ssh() {
  : "${VM_HOST:?Define VM_HOST en .env (salida public_ip de Terraform)}"
  local key="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
  ssh -i "${key/#\~/$HOME}" -o IdentitiesOnly=yes -o ServerAliveInterval=30 "ubuntu@$VM_HOST" "$@"
}

# Docker del equipo donde vive el clúster.
d() {
  if [ "$TARGET" = shared ]; then vm_ssh "sudo docker $(printf '%q ' "$@")"; else docker "$@"; fi
}

k() {
  case "$TARGET" in
    local | shared) d exec -i "$CLUSTER_NAME" kubectl "$@" ;;
    vm) sudo k3s kubectl "$@" ;;
    ssh) vm_ssh "sudo k3s kubectl $(printf '%q ' "$@")" ;;
    *) echo "destino desconocido: $TARGET (local|shared|ssh|vm)" >&2; return 1 ;;
  esac
}

import_image() {
  case "$TARGET" in
    local | shared) docker save "$1" | d exec -i "$CLUSTER_NAME" ctr -n k8s.io images import - ;;
    vm) docker save "$1" | sudo k3s ctr images import - ;;
    ssh) docker save "$1" | vm_ssh "sudo k3s ctr images import -" ;;
  esac
}

# Consulta la API del agente desde su propio pod (el token no sale del clúster).
agent_get() {
  k exec -n ops deploy/agent -- python -c \
    "import os,sys,urllib.request as u; print(u.urlopen(u.Request('http://127.0.0.1:8080'+sys.argv[1], headers={'Authorization':'Bearer '+os.environ['AGENT_TOKEN']})).read().decode())" "$1"
}
