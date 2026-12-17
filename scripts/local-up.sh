#!/usr/bin/env bash
# Crea un k3s dentro de Docker y despliega todo. Los puertos solo escuchan en 127.0.0.1.
# Uso: local-up.sh [local|shared]
source "$(dirname "$0")/lib.sh" "${1:-local}"

case "$TARGET" in
  local)
    PORTS=(-p 127.0.0.1:5678:5678 -p 127.0.0.1:8080:8080 -p 127.0.0.1:9090:9090 -p 127.0.0.1:3000:3000)
    EXTRA=() K3S_EXTRA=() ;;
  shared)
    # Puertos altos para no chocar con lo que ya corre, y topes para no ahogarlo.
    PORTS=(-p 127.0.0.1:15678:5678 -p 127.0.0.1:18080:8080 -p 127.0.0.1:19090:9090 -p 127.0.0.1:13000:3000)
    EXTRA=(--memory "${K3S_MEMORY:-2800m}" --memory-swap 4g --cpus 1.5 --restart unless-stopped)
    K3S_EXTRA=(--disable metrics-server,servicelb)
    # Kubernetes reciente rechaza cgroup v1 (Ubuntu 20.04) salvo que se pida.
    if [ "$(vm_ssh 'stat -fc %T /sys/fs/cgroup')" != cgroup2fs ]; then
      K3S_EXTRA+=(--kubelet-arg=fail-cgroupv1=false)
    fi ;;
  *) echo "Uso: local-up.sh [local|shared]" >&2; exit 1 ;;
esac

if ! d inspect "$CLUSTER_NAME" >/dev/null 2>&1; then
  d run -d --name "$CLUSTER_NAME" --hostname "$CLUSTER_NAME" --privileged \
    "${PORTS[@]}" ${EXTRA[@]+"${EXTRA[@]}"} \
    rancher/k3s:v1.37.4-k3s1 server --disable traefik ${K3S_EXTRA[@]+"${K3S_EXTRA[@]}"}
else
  d start "$CLUSTER_NAME" >/dev/null
fi
echo "Esperando a k3s..."
for _ in $(seq 60); do
  k get serviceaccount default >/dev/null 2>&1 && k get nodes 2>/dev/null | grep -qw Ready && break
  sleep 3
done
"$ROOT/scripts/deploy.sh" "$TARGET"
if [ "$TARGET" = local ]; then
  "$ROOT/scripts/tunnel.sh" local
else
  echo "Abre el túnel en otra terminal: scripts/tunnel.sh $TARGET"
fi
