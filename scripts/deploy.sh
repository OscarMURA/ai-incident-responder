#!/usr/bin/env bash
# Construye las imágenes ARM64 y aplica los manifiestos. Uso: deploy.sh [local|ssh|vm]
source "$(dirname "$0")/lib.sh"

b64() { printf '%s' "$1" | base64 | tr -d '\n'; }
existing() { k get secret "$2" -n "$1" -o "jsonpath={.data.$3}" 2>/dev/null | base64 -d 2>/dev/null || true; }
random() { openssl rand -hex 24; }
secret() { # namespace nombre CLAVE=valor...
  local ns="$1" name="$2"; shift 2
  { printf 'apiVersion: v1\nkind: Secret\nmetadata: {name: %s, namespace: %s}\ndata:\n' "$name" "$ns"
    for pair in "$@"; do printf '  %s: "%s"\n' "${pair%%=*}" "$(b64 "${pair#*=}")"; done
  } | k apply -f -
}

LLM_MODE="${LLM_MODE:-mock}"
if [ "$LLM_MODE" != mock ]; then
  : "${LLM_BASE_URL:?}" "${LLM_MODEL:?}" "${LLM_API_KEY:?}"
fi

docker build -q --platform linux/arm64 -t demo-api:local "$ROOT/app"
docker build -q --platform linux/arm64 -t incident-agent:local "$ROOT/agent"
import_image demo-api:local
import_image incident-agent:local

k apply -f - < "$ROOT/deploy/base/namespaces.yaml"

# Si no se definen en .env, se conservan los ya desplegados o se generan.
AGENT_TOKEN="${AGENT_TOKEN:-$(existing ops agent-secrets AGENT_TOKEN)}"
AGENT_TOKEN="${AGENT_TOKEN:-$(random)}"
GRAFANA_PASSWORD="${GRAFANA_PASSWORD:-$(existing ops grafana-secrets GF_SECURITY_ADMIN_PASSWORD)}"
GRAFANA_PASSWORD="${GRAFANA_PASSWORD:-$(random)}"
N8N_ENCRYPTION_KEY="${N8N_ENCRYPTION_KEY:-$(existing ops n8n-secrets N8N_ENCRYPTION_KEY)}"
N8N_ENCRYPTION_KEY="${N8N_ENCRYPTION_KEY:-$(random)}"

secret ops agent-secrets "AGENT_TOKEN=$AGENT_TOKEN" "LLM_MODE=$LLM_MODE" \
  "LLM_BASE_URL=${LLM_BASE_URL:-}" "LLM_MODEL=${LLM_MODEL:-}" "LLM_API_KEY=${LLM_API_KEY:-}"
secret ops n8n-secrets "AGENT_TOKEN=$AGENT_TOKEN" "N8N_ENCRYPTION_KEY=$N8N_ENCRYPTION_KEY"
secret ops grafana-secrets "GF_SECURITY_ADMIN_PASSWORD=$GRAFANA_PASSWORD"

k create configmap n8n-workflow -n ops --from-file=workflow.json=/dev/stdin --dry-run=client -o yaml \
  < "$ROOT/n8n/workflow.json" | k apply -f -

for f in demo-api agent n8n monitoring grafana networkpolicies; do
  k apply -f - < "$ROOT/deploy/base/$f.yaml"
done

# Las imágenes usan la etiqueta fija "local" y la configuración se lee al arrancar.
k rollout restart -n demo deploy/demo-api
k rollout restart -n ops deploy/agent deploy/n8n deploy/prometheus deploy/alertmanager deploy/grafana
k rollout status -n demo deploy/demo-api --timeout=180s
for d in agent n8n prometheus alertmanager grafana; do
  k rollout status -n ops "deploy/$d" --timeout=600s
done
echo "Listo. Abre el acceso con: scripts/tunnel.sh $TARGET"
