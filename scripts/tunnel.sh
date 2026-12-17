#!/usr/bin/env bash
# Acceso a n8n (5678), agente (8080), Prometheus (9090) y Grafana (3000) en localhost.
source "$(dirname "$0")/lib.sh"
FORWARDS="n8n:5678 agent:8080 prometheus:9090 grafana:3000"

# Reinicia los port-forward dentro del contenedor de k3s.
forward_in_container() {
  for f in $FORWARDS; do
    # Se reinicia el túnel: tras un redespliegue el anterior apunta a un pod que ya no existe.
    # La imagen de k3s no trae pkill, por eso se buscan los procesos en /proc.
    d exec "$CLUSTER_NAME" sh -c \
      "for p in /proc/[0-9]*; do [ \${p#/proc/} != \$\$ ] && tr '\\0' ' ' 2>/dev/null < \$p/cmdline | grep -q 'port-forward.*svc/${f%:*} ' && kill \${p#/proc/}; done; true"
    d exec -d "$CLUSTER_NAME" sh -c \
      "while true; do kubectl port-forward --address 0.0.0.0 -n ops svc/${f%:*} ${f#*:}:${f#*:} ; sleep 2; done"
  done
}

case "$TARGET" in
  local)
    forward_in_container
    # No avisar hasta que n8n y el agente respondan de verdad.
    for url in localhost:5678/healthz localhost:8080/health; do
      for _ in $(seq 30); do curl -fs -m2 "http://$url" >/dev/null && break; sleep 2; done
    done
    echo "Disponible en http://localhost:5678 (n8n), :8080, :9090 y :3000" ;;
  shared)
    forward_in_container
    key="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
    echo "Túnel a http://localhost:5678 (n8n), :8080, :9090 y :3000. Ctrl+C para cerrar."
    exec ssh -N -i "${key/#\~/$HOME}" -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
      -L 5678:127.0.0.1:15678 -L 8080:127.0.0.1:18080 -L 9090:127.0.0.1:19090 -L 3000:127.0.0.1:13000 \
      "ubuntu@${VM_HOST:?}" ;;
  ssh)
    remote=""; args=()
    for f in $FORWARDS; do
      remote+="sudo k3s kubectl port-forward -n ops svc/${f%:*} ${f#*:}:${f#*:} & "
      args+=(-L "${f#*:}:127.0.0.1:${f#*:}")
    done
    echo "Túnel abierto; Ctrl+C para cerrar."
    key="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
    ssh -t -i "${key/#\~/$HOME}" "${args[@]}" "ubuntu@${VM_HOST:?}" "trap 'kill 0' EXIT HUP INT; $remote wait" ;;
  *) echo "Uso: tunnel.sh [local|shared|ssh]" >&2; exit 1 ;;
esac
