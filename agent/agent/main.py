import hmac
import html
import logging
from typing import Literal

from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

from . import llm
from .cluster import Cluster
from .config import Settings
from .redact import redact
from .store import Store

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("agent")


class Decision(BaseModel):
    decision: Literal["aprobar", "rechazar"]
    approver: str = Field(min_length=1, max_length=80)


class ApprovalUrl(BaseModel):
    url: str = Field(max_length=500, pattern=r"^https?://")


def gather(cluster) -> dict:
    """Cada fuente puede fallar por separado sin tumbar el diagnóstico."""
    context = {}
    for name, source in (("logs", cluster.logs), ("eventos", cluster.events), ("metricas", cluster.metrics)):
        try:
            context[name] = source()
        except Exception as exc:  # noqa: BLE001
            log.warning("no se pudo leer %s: %s", name, exc)
            context[name] = "" if name == "logs" else f"no disponible ({type(exc).__name__})"
    context["logs"] = redact(context["logs"])[-6000:]
    if isinstance(context["eventos"], list):
        context["eventos"] = [redact(e) for e in context["eventos"]]
    return context


def summary(incident: dict) -> str:
    d = incident["diagnosis"]
    evidence = " | ".join(d["evidencia"]) or "sin evidencia"
    warning = " SIN ACCIÓN PROPUESTA: aprobar no ejecutará nada." if d["accion"] == "none" else ""
    # Se muestra en un formulario web: el texto derivado de logs va escapado.
    return html.escape(f"Incidente {incident['id']}. Causa probable: {d['causa_probable']}. "
            f"Acción propuesta: {d['accion']} (confianza {d['confianza']}). Evidencia: {evidence}{warning}", quote=False)


def create_app(settings: Settings | None = None, cluster=None) -> FastAPI:
    settings = settings or Settings()
    if not settings.token:
        raise RuntimeError("AGENT_TOKEN es obligatorio")
    cluster = cluster or Cluster(settings)
    store = Store(settings.db_path)
    store.recover()

    def auth(authorization: str = Header(default="")):
        if not hmac.compare_digest(authorization.encode(), f"Bearer {settings.token}".encode()):
            raise HTTPException(401, "no autorizado")

    def found(incident_id: str) -> dict:
        incident = store.get(incident_id)
        if incident is None:
            raise HTTPException(404, "incidente no existe")
        return incident

    app = FastAPI(title="incident-agent")

    @app.get("/health")
    def health():
        return {"status": "ok"}

    @app.post("/incidents", dependencies=[Depends(auth)])
    def create(payload: dict):
        alerts = [a for a in payload.get("alerts", []) if a.get("status") == "firing"]
        if not alerts:
            raise HTTPException(422, "sin alertas activas")
        labels = alerts[0].get("labels", {})
        name = str(labels.get("alertname", "desconocida"))[:100]
        alert = {"alertname": name, "startsAt": str(alerts[0].get("startsAt", ""))[:40]}
        incident, duplicate = store.open_incident(f"{name}/{settings.namespace}/{settings.deployment}", alert)
        if duplicate:
            return {"id": incident["id"], "duplicate": True, "status": incident["status"]}
        context = {"alert_name": name, **gather(cluster)}
        diagnosis = llm.diagnose(context, settings)
        diagnosis["causa_probable"] = redact(diagnosis["causa_probable"])
        diagnosis["evidencia"] = [redact(e) for e in diagnosis["evidencia"]]
        incident.update(status="pending", diagnosis=diagnosis)
        store.update(incident["id"], "diagnostico", {**diagnosis, "modo": settings.llm_mode},
                     status="pending", diagnosis=diagnosis)
        return {**incident, "duplicate": False, "resumen": summary(incident)}

    @app.post("/incidents/{incident_id}/approval-url", dependencies=[Depends(auth)])
    def approval_url(incident_id: str, body: ApprovalUrl):
        found(incident_id)
        store.update(incident_id, "esperando_aprobacion", {}, approval_url=body.url)
        return {"ok": True}

    @app.post("/incidents/{incident_id}/decision", dependencies=[Depends(auth)])
    def decide(incident_id: str, body: Decision):
        incident = found(incident_id)
        approved = body.decision == "aprobar"
        action = incident.get("diagnosis", {}).get("accion", "none")
        if not store.update(incident_id, "decision", body.model_dump(), expected="pending",
                            status="executing" if approved else "rejected", approver=body.approver):
            store.update(incident_id, "decision_ignorada", body.model_dump())
            raise HTTPException(409, "el incidente ya no admite decisiones")
        if not approved:
            return store.get(incident_id)
        if action != "restart_deployment":
            store.update(incident_id, "sin_accion", {"accion": action}, status="no_action")
            return store.get(incident_id)
        try:
            cluster.restart_deployment()
            store.update(incident_id, "accion_ejecutada",
                         {"accion": action, "objetivo": f"{settings.namespace}/{settings.deployment}"})
            recovered = cluster.verify_recovery()
        except Exception as exc:  # noqa: BLE001
            log.exception("fallo ejecutando la acción")
            store.update(incident_id, "error", {"tipo": type(exc).__name__}, status="failed")
            return store.get(incident_id)
        result = "resolved" if recovered else "failed"
        store.update(incident_id, "verificacion", {"recuperado": recovered}, status=result)
        return store.get(incident_id)

    @app.get("/incidents", dependencies=[Depends(auth)])
    def incidents():
        return store.recent()

    @app.get("/incidents/{incident_id}", dependencies=[Depends(auth)])
    def incident(incident_id: str):
        return found(incident_id)

    @app.get("/audit", dependencies=[Depends(auth)])
    def audit():
        return store.audit()

    return app
