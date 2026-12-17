"""Incidentes y bitácora de auditoría en SQLite. La bitácora solo se agrega."""
import json
import sqlite3
import threading
import uuid
from datetime import datetime, timezone


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


class Store:
    def __init__(self, path: str):
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.lock = threading.Lock()
        with self.lock, self.db:
            self.db.executescript("""
                CREATE TABLE IF NOT EXISTS incidents(
                  id TEXT PRIMARY KEY, fingerprint TEXT, status TEXT, data TEXT);
                CREATE TABLE IF NOT EXISTS audit(
                  seq INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT, incident_id TEXT,
                  event TEXT, detail TEXT);
            """)

    def _log(self, incident_id: str, event: str, detail: dict):
        self.db.execute("INSERT INTO audit(at, incident_id, event, detail) VALUES(?,?,?,?)",
                        (now(), incident_id, event, json.dumps(detail, ensure_ascii=False)))

    def open_incident(self, fingerprint: str, alert: dict) -> tuple[dict, bool]:
        """Devuelve (incidente, es_duplicado)."""
        with self.lock, self.db:
            row = self.db.execute(
                "SELECT id FROM incidents WHERE fingerprint=? AND status IN ('diagnosing','pending','executing')",
                (fingerprint,)).fetchone()
            if row:
                current = self._get(row[0])
                # Misma caída (mismo inicio) o algo en curso: es un duplicado.
                if current["status"] != "pending" or current["alert"].get("startsAt") == alert.get("startsAt"):
                    return current, True
                # Es una caída nueva: el pendiente quedó obsoleto y ya no se puede aprobar.
                current["status"] = "superseded"
                self.db.execute("UPDATE incidents SET status=?, data=? WHERE id=?",
                                ("superseded", json.dumps(current, ensure_ascii=False), current["id"]))
                self._log(current["id"], "reemplazado", {"inicio_nueva_alerta": alert.get("startsAt")})
            incident = {"id": uuid.uuid4().hex[:12], "created_at": now(), "status": "diagnosing", "alert": alert}
            self.db.execute("INSERT INTO incidents VALUES(?,?,?,?)",
                            (incident["id"], fingerprint, "diagnosing", json.dumps(incident)))
            self._log(incident["id"], "alerta_recibida", alert)
            return incident, False

    def _get(self, incident_id: str) -> dict | None:
        row = self.db.execute("SELECT status, data FROM incidents WHERE id=?", (incident_id,)).fetchone()
        return {**json.loads(row[1]), "status": row[0]} if row else None

    def get(self, incident_id: str) -> dict | None:
        with self.lock:
            return self._get(incident_id)

    def update(self, incident_id: str, event: str, detail: dict, expected: str | None = None, **changes) -> bool:
        """Cambia el incidente; con `expected` la transición es atómica (una sola decisión)."""
        with self.lock, self.db:
            incident = self._get(incident_id)
            if incident is None or (expected and incident["status"] != expected):
                return False
            incident.update(changes)
            self.db.execute("UPDATE incidents SET status=?, data=? WHERE id=?",
                            (incident["status"], json.dumps(incident, ensure_ascii=False), incident_id))
            self._log(incident_id, event, detail)
            return True

    def recover(self):
        """Tras un reinicio del agente, cierra lo que quedó a medias para no bloquear alertas nuevas."""
        with self.lock:
            ids = [r[0] for r in self.db.execute(
                "SELECT id FROM incidents WHERE status IN ('diagnosing','executing')")]
        for incident_id in ids:
            self.update(incident_id, "interrumpido", {}, status="interrupted")

    def recent(self, limit: int = 20) -> list[dict]:
        with self.lock:
            rows = self.db.execute("SELECT id FROM incidents ORDER BY rowid DESC LIMIT ?", (limit,)).fetchall()
            return [self._get(r[0]) for r in rows]

    def audit(self, limit: int = 200) -> list[dict]:
        with self.lock:
            rows = self.db.execute(
                "SELECT at, incident_id, event, detail FROM audit ORDER BY seq DESC LIMIT ?", (limit,)).fetchall()
        return [{"at": a, "incident_id": i, "event": e, "detail": json.loads(d)} for a, i, e, d in reversed(rows)]
