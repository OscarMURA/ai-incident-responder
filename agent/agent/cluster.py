"""Acceso mínimo a la API de Kubernetes y a Prometheus. No ejecuta comandos."""
import time
from datetime import datetime, timezone
from pathlib import Path

import httpx

from .config import Settings

SA = Path("/var/run/secrets/kubernetes.io/serviceaccount")


class Cluster:
    def __init__(self, settings: Settings):
        self.s = settings

    def _api(self) -> httpx.Client:
        # El token se lee en cada uso porque Kubernetes lo rota.
        return httpx.Client(
            base_url="https://kubernetes.default.svc",
            headers={"Authorization": f"Bearer {(SA / 'token').read_text()}"},
            verify=str(SA / "ca.crt"),
            timeout=15,
        )

    def _pods(self, api: httpx.Client) -> list[dict]:
        r = api.get(f"/api/v1/namespaces/{self.s.namespace}/pods",
                    params={"labelSelector": f"app={self.s.deployment}"})
        r.raise_for_status()
        return r.json()["items"]

    def logs(self) -> str:
        with self._api() as api:
            out = []
            for pod in self._pods(api)[:3]:
                name = pod["metadata"]["name"]
                r = api.get(f"/api/v1/namespaces/{self.s.namespace}/pods/{name}/log",
                            params={"tailLines": 60})
                out.append(f"--- {name} ---\n{r.text if r.is_success else 'sin logs'}")
            return "\n".join(out)

    def events(self) -> list[str]:
        with self._api() as api:
            r = api.get(f"/api/v1/namespaces/{self.s.namespace}/events")
            r.raise_for_status()
        items = sorted(r.json()["items"], key=lambda e: e.get("lastTimestamp") or e.get("eventTime") or "")
        return [f"{e.get('type')} {e.get('reason')} {e['involvedObject']['name']}: {e.get('message')}"
                for e in items if e["involvedObject"]["name"].startswith(self.s.deployment)][-15:]

    def metrics(self) -> dict:
        job = self.s.deployment
        queries = {
            "up": f'up{{job="{job}"}}',
            "memoria_bytes": f'last_over_time(process_resident_memory_bytes{{job="{job}"}}[5m])',
            "peticiones_por_segundo": f'sum(rate(demo_requests_total{{job="{job}"}}[5m]))',
        }
        result = {}
        with httpx.Client(base_url=self.s.prometheus_url, timeout=10) as prom:
            for name, query in queries.items():
                r = prom.get("/api/v1/query", params={"query": query})
                r.raise_for_status()
                result[name] = [v["value"][1] for v in r.json()["data"]["result"]]
        return result

    def restart_deployment(self) -> None:
        """Equivalente a `kubectl rollout restart`."""
        now = datetime.now(timezone.utc).isoformat()
        patch = {"spec": {"template": {"metadata": {"annotations": {
            "kubectl.kubernetes.io/restartedAt": now}}}}}
        with self._api() as api:
            api.patch(
                f"/apis/apps/v1/namespaces/{self.s.namespace}/deployments/{self.s.deployment}",
                json=patch,
                headers={"Content-Type": "application/strategic-merge-patch+json"},
            ).raise_for_status()

    def _rolled_out(self) -> bool:
        with self._api() as api:
            r = api.get(f"/apis/apps/v1/namespaces/{self.s.namespace}/deployments/{self.s.deployment}")
            r.raise_for_status()
        d = r.json()
        want, st = d["spec"]["replicas"], d.get("status", {})
        return (st.get("observedGeneration", 0) >= d["metadata"]["generation"]
                and st.get("updatedReplicas", 0) == want
                and st.get("availableReplicas", 0) == want
                and st.get("replicas", 0) == want)

    def verify_recovery(self) -> bool:
        deadline = time.monotonic() + self.s.verify_timeout
        while time.monotonic() < deadline:
            try:
                # Además del rollout y /health, Prometheus debe volver a ver el servicio.
                if (self._rolled_out() and httpx.get(self.s.health_url, timeout=3).is_success
                        and self.metrics()["up"] == ["1"]):
                    return True
            except httpx.HTTPError:
                pass
            time.sleep(self.s.verify_interval)
        return False
