# Guion de video (2 minutos)

| Tiempo | En pantalla | Qué digo |
|---|---|---|
| 0:00–0:15 | Diagrama del README | "Cuando un servicio cae, se pierde tiempo juntando información. Este asistente la junta y propone una acción, pero yo apruebo." |
| 0:15–0:30 | `infra/main.tf` y la regla de seguridad | "El repo incluye Terraform para una VM dedicada. Esta demo corre en una VM que ya tenía, con k3s aislado en un contenedor y acceso solo por túnel SSH." |
| 0:30–0:45 | `scripts/break.sh` y Grafana | "Provoco la falla: el servicio deja de responder y la métrica `up` cae a cero." |
| 0:45–1:10 | `scripts/status.sh` | "Alertmanager avisa a n8n, el agente reúne logs, eventos y métricas, filtra secretos y devuelve causa probable y acción." |
| 1:10–1:30 | Formulario de n8n | "Nada se ejecuta sin aprobación. El modelo solo puede elegir de una lista fija." |
| 1:30–1:45 | Grafana recuperada y `status.sh local --audit` | "El agente reinicia, verifica y deja registro de quién aprobó y qué pasó." |
| 1:45–2:00 | Workflow de CI en GitHub | "El pipeline corre pruebas, escanea imágenes, Terraform y secretos. Limitación principal: un solo tipo de falla, por ahora." |

Graba con la VM ya desplegada y el túnel abierto. No muestres `.env`, la IP ni OCIDs.
