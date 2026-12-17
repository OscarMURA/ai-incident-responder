#!/usr/bin/env bash
# Provoca la falla: demo-api deja de responder. Uso: break.sh [local|ssh|vm]
source "$(dirname "$0")/lib.sh"
# Si la alerta anterior sigue activa, Alertmanager no avisa de nuevo: hay que esperar a que se apague.
firing() { k exec -n ops deploy/prometheus -- wget -qO- http://127.0.0.1:9090/api/v1/alerts | grep -q DemoApiDown; }
if firing; then
  echo "Esperando a que se apague la alerta anterior..."
  for _ in $(seq 30); do firing || break; sleep 3; done
  if firing; then
    echo "La alerta sigue activa (¿rechazaste el reinicio?). Restaura con:" >&2
    echo "  kubectl rollout restart -n demo deploy/demo-api   (local: antepón 'docker exec $CLUSTER_NAME')" >&2
    exit 1
  fi
  sleep 15
fi
k exec -n demo deploy/demo-api -- python -c \
  "import urllib.request as u; print(u.urlopen(u.Request('http://127.0.0.1:8000/chaos/hang', method='POST')).read().decode())"
echo "Falla inyectada. La alerta tarda cerca de 30 s. Sigue con: scripts/status.sh $TARGET"
