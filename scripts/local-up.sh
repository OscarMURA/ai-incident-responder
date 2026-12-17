#!/usr/bin/env bash
# Crea un k3s dentro de Docker y despliega todo. Los puertos solo escuchan en 127.0.0.1.
source "$(dirname "$0")/lib.sh" local

if ! docker inspect "$CLUSTER_NAME" >/dev/null 2>&1; then
  docker run -d --name "$CLUSTER_NAME" --hostname "$CLUSTER_NAME" --privileged \
    -p 127.0.0.1:5678:5678 -p 127.0.0.1:8080:8080 -p 127.0.0.1:9090:9090 -p 127.0.0.1:3000:3000 \
    rancher/k3s:v1.37.4-k3s1 server --disable traefik
else
  docker start "$CLUSTER_NAME" >/dev/null
fi
echo "Esperando a k3s..."
for _ in $(seq 60); do
  k get serviceaccount default >/dev/null 2>&1 && k get nodes 2>/dev/null | grep -qw Ready && break
  sleep 3
done
"$ROOT/scripts/deploy.sh" local
"$ROOT/scripts/tunnel.sh" local
