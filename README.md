# ai-incident-responder

Asistente de IA para responder incidentes en Kubernetes con **aprobación humana obligatoria**.
Proyecto independiente de portafolio.

## El problema

Cuando un servicio cae, quien está de turno junta logs, eventos y métricas a mano antes de
decidir qué hacer. Este proyecto automatiza esa recolección y propone una acción, pero la
decisión sigue siendo de una persona y todo queda registrado.

## Arquitectura

```mermaid
flowchart LR
  subgraph k3s
    subgraph demo
      API[demo-api · FastAPI]
    end
    subgraph ops
      P[Prometheus] --> AM[Alertmanager] --> N[n8n]
      N <--> A[agente · FastAPI]
      A --> DB[(SQLite: auditoría)]
      G[Grafana] --> P
    end
  end
  P -- scrape --> API
  A -- logs, eventos, reinicio (RBAC mínimo) --> API
  A -- métricas --> P
  A -- datos filtrados --> LLM[Modelo de lenguaje o modo simulado]
  H((Operador)) -- túnel SSH: aprobar / rechazar --> N
```

1. `scripts/break.sh` deja a `demo-api` sin responder.
2. Prometheus dispara `DemoApiDown` y Alertmanager avisa a n8n.
3. n8n pide al agente un diagnóstico y queda esperando en un formulario.
4. La persona aprueba o rechaza.
5. Si aprueba, el agente reinicia el deployment, verifica la recuperación (rollout, `/health` y
   Prometheus) y lo registra.

## Estado

Probado en local (ARM64): la demo completa, varias veces seguidas, el rechazo y el diagnóstico con
un modelo real (`deepseek-v4.1-flash` por la API de DigitalOcean, servicio de pago por uso).
**Pendiente de probar en la VM de Oracle:** Terraform `apply`, `cloud-init`, `deploy.sh ssh`,
`tunnel.sh ssh` y el workflow `deploy`.

El botón del formulario no funciona en algunos navegadores integrados que bloquean peticiones a
`localhost` desde páginas aisladas; usa un navegador normal.

## Correr en local

Requisitos: Docker (unos 6 GB de RAM) en un equipo ARM64, por ejemplo un Mac con Apple Silicon.
En x86_64 haría falta emulación ARM64 y no se ha probado. También `openssl` y `python3`.

```bash
cp .env.example .env
```

```bash
scripts/local-up.sh
```

No hace falta instalar Kubernetes: k3s corre dentro de un contenedor y los puertos solo
escuchan en `127.0.0.1`.

## Correr la demo

```bash
scripts/break.sh
```

La alerta tarda entre 30 y 60 segundos (si vienes de una corrida anterior, el script espera
primero a que se apague la alerta vieja). Consulta el incidente:

```bash
scripts/status.sh
```

Abre el enlace "Aprobar o rechazar", elige y envía. Después:

```bash
scripts/status.sh local --audit
```

Si llega una caída nueva mientras había un incidente sin decidir, el viejo queda `superseded`
y ya no se puede aprobar.

Prueba automática de punta a punta, dos veces seguidas (aprueba sola, solo para pruebas):

```bash
scripts/demo-test.sh local 2
```

Grafana está en http://localhost:3000 (usuario `admin`; la contraseña es la de `.env`, o la
generada, que puedes leer del secreto `grafana-secrets`). En http://localhost:5678 puedes
crear la cuenta de propietario de n8n para ver el flujo.

## Usar un modelo real

En `.env` pon `LLM_MODE=openai`, `LLM_BASE_URL`, `LLM_MODEL` y `LLM_API_KEY` de cualquier
proveedor con API compatible con `/chat/completions` (hay proveedores con capa gratuita), y
vuelve a ejecutar `scripts/deploy.sh`. Una variable puesta en la terminal tiene prioridad sobre
`.env`; por ejemplo `LLM_MODE=mock scripts/deploy.sh` vuelve al modo simulado.

## Desplegar en Oracle Cloud (Always Free)

Requisitos: cuenta OCI, `~/.oci/config` configurado, una llave SSH y Terraform.

Límite vigente de Ampere A1 Always Free según la
[documentación de Oracle](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm)
(consultada en diciembre de 2026): **2 OCPU y 12 GB**. Confírmalo en tu consola antes de crear
nada. Oracle puede reclamar instancias ociosas de la capa gratuita.

```bash
cp infra/terraform.tfvars.example infra/terraform.tfvars
```

```bash
terraform -chdir=infra init
```

```bash
terraform -chdir=infra plan -out=vm.tfplan
```

Revisa el plan y solo entonces:

```bash
terraform -chdir=infra apply vm.tfplan
```

Pon `VM_HOST` (la salida `public_ip`) y `SSH_KEY` en `.env`, espera a que cloud-init termine
(unos minutos) y despliega desde tu equipo:

```bash
scripts/deploy.sh ssh
```

```bash
scripts/tunnel.sh ssh
```

Con el túnel abierto, en otra terminal:

```bash
scripts/demo-test.sh ssh 2
```

Si aparece `Out of host capacity`, cambia `availability_domain_index` o reintenta más tarde.
No cambies a una forma de pago.

El estado de Terraform queda en tu equipo y no se versiona.

### Despliegue desde GitHub Actions (opcional)

El workflow `deploy` es manual y usa un runner *self-hosted* con la etiqueta `incident-vm`,
instalado en la VM (Settings → Actions → Runners). Así no hay que abrir SSH a GitHub.
Úsalo solo con el repositorio privado: en uno público, un tercero podría intentar ejecutar
código en el runner.

## En una VM que ya tiene otros servicios

Si el cupo gratuito ya lo ocupa una VM con otras cosas, no hace falta Terraform ni instalar
Kubernetes: k3s corre en un contenedor, con tope de memoria y CPU y puertos solo en
`127.0.0.1`. Requiere Docker en la VM, `sudo` sin contraseña y unos 3 GB libres. Las imágenes
se construyen en tu equipo (ARM64).

En `.env` define `VM_HOST` y `SSH_KEY`, y luego:

```bash
scripts/local-up.sh shared
```

```bash
scripts/tunnel.sh shared
```

Los demás scripts aceptan el mismo destino: `break.sh shared`, `status.sh shared`,
`demo-test.sh shared 2`. El túnel usa los puertos locales de siempre, así que detén antes el
clúster local. El contenedor es privilegiado: úsalo solo en una VM tuya.

## Destruir

```bash
scripts/destroy.sh local
```

```bash
scripts/destroy.sh shared
```

```bash
scripts/destroy.sh cloud
```

## Seguridad

- En la nube solo entra SSH con llave y desde una IP `/32`. Kubernetes, n8n, Prometheus y
  Grafana se usan por túnel.
- El modelo **no ejecuta comandos**: elige entre `restart_deployment` y `none`. El objetivo
  viene de la configuración, no del modelo ni de la alerta.
- La cuenta de servicio del agente solo lee pods, logs y eventos, y modifica un deployment.
- Los logs se tratan como datos no confiables y los secretos se filtran antes de enviarlos.
- `NetworkPolicy`: solo n8n llama al agente y solo Alertmanager llama a n8n.
- Cada paso (alerta, diagnóstico, quién decidió, acción, resultado) queda en la bitácora.

## Decisiones

| Decisión | Motivo |
|---|---|
| k3s | Kubernetes real con poco consumo |
| Manifiestos planos, sin Helm | Pocos recursos; se leen completos |
| Sin `livenessProbe` en demo-api | Kubernetes lo reiniciaría solo y no habría nada que aprobar |
| Aprobación con el nodo *Wait* de n8n | No requiere exponer nada ni crear bots |
| SQLite | Un solo agente; no justifica un servidor de base de datos |
| Imágenes importadas directo en k3s | Evita un registro y sus credenciales |
| Trivy y gitleaks como contenedores con versión fija | Mismo comando en local y en CI |

## Limitaciones

- Un solo tipo de falla y una sola acción.
- Si apruebas un formulario viejo (ya decidido o reemplazado por una caída nueva) no se ejecuta
  nada, pero n8n igual muestra "respuesta registrada". La verdad está en `scripts/status.sh`;
  la bitácora lo anota como `decision_ignorada`.
- La falla es inyectada a propósito.
- El nombre de quien aprueba es declarado, no autenticado: quien tenga acceso al túnel puede
  aprobar.
- La bitácora solo se agrega desde la aplicación, pero no es a prueba de manipulación.
- El filtro de secretos usa patrones conocidos; puede dejar pasar formatos propios.
- El modo simulado no razona: responde por reglas para probar el flujo sin llave.
- n8n lee `AGENT_TOKEN` desde variables de entorno (`N8N_BLOCK_ENV_ACCESS_IN_NODE=false`).
- Una sola VM, sin alta disponibilidad ni copias de seguridad.
