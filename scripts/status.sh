#!/usr/bin/env bash
# Muestra el último incidente y su enlace de aprobación. Uso: status.sh [local|ssh|vm] [--audit]
source "$(dirname "$0")/lib.sh"
if [ "${2:-}" = --audit ]; then
  agent_get /audit | python3 -m json.tool --no-ensure-ascii
else
  agent_get /incidents | python3 -c '
import json, sys
items = json.load(sys.stdin)
if not items:
    sys.exit("Aún no hay incidentes.")
i = items[0]
d = i.get("diagnosis", {})
print("Incidente:", i["id"], "| estado:", i["status"])
print("Causa probable:", d.get("causa_probable"))
print("Acción:", d.get("accion"), "| confianza:", d.get("confianza"))
for e in d.get("evidencia", []):
    print("  -", e)
if i["status"] == "pending":
    print("Aprobar o rechazar:", i.get("approval_url", "(enlace aún no disponible)"))
'
fi
