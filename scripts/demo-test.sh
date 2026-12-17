#!/usr/bin/env bash
# Prueba de punta a punta: falla -> alerta -> diagnóstico -> aprobación -> recuperación.
# Requiere el túnel abierto. Uso: demo-test.sh [local|ssh|vm] [repeticiones]
source "$(dirname "$0")/lib.sh"
RUNS="${2:-2}"

latest() { agent_get /incidents | python3 -c "import json,sys; i=json.load(sys.stdin); print(i[0].get('$1','') if i else '')"; }
wait_for() { # campo valor segundos
  local end=$((SECONDS + $3))
  until [ "$(latest "$1")" = "$2" ]; do
    [ $SECONDS -lt $end ] || { echo "FALLO: $1 no llegó a '$2' (estado: $(latest status))" >&2; exit 1; }
    sleep 3
  done
}

for run in $(seq "$RUNS"); do
  echo "== Corrida $run de $RUNS"
  previous="$(latest id)"
  start=$SECONDS
  "$ROOT/scripts/break.sh" "$TARGET" >/dev/null
  until [ "$(latest id)" != "$previous" ]; do
    [ $((SECONDS - start)) -lt 180 ] || { echo "FALLO: no se creó el incidente" >&2; exit 1; }
    sleep 3
  done
  wait_for status pending 90
  until url="$(latest approval_url)"; [ -n "$url" ]; do sleep 2; done
  echo "   incidente $(latest id) pendiente a los $((SECONDS - start)) s"
  sleep 3
  curl -fsS -o /dev/null -F field-0=aprobar -F field-1=prueba-automatica "$url"
  wait_for status resolved 180
  echo "   recuperado a los $((SECONDS - start)) s"
done
echo "OK: $RUNS corridas completas"
