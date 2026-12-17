"""Un incidente sin decidir no puede tapar una caída posterior."""
from test_agent import AUTH, decide, make


def alert(starts_at):
    return {"alerts": [{"status": "firing", "labels": {"alertname": "DemoApiDown"}, "startsAt": starts_at}]}


def test_repeat_of_same_outage_is_duplicate(tmp_path):
    client, _ = make(tmp_path)
    first = client.post("/incidents", headers=AUTH, json=alert("10:00")).json()
    again = client.post("/incidents", headers=AUTH, json=alert("10:00")).json()
    assert again["duplicate"] is True and again["id"] == first["id"]


def test_new_outage_supersedes_pending_incident(tmp_path):
    client, cluster = make(tmp_path)
    old = client.post("/incidents", headers=AUTH, json=alert("10:00")).json()
    new = client.post("/incidents", headers=AUTH, json=alert("11:00")).json()
    assert new["duplicate"] is False and new["id"] != old["id"]
    # La aprobación vieja ya no puede ejecutar nada.
    assert decide(client, old["id"]).status_code == 409
    assert cluster.restarts == 0
    assert client.get("/audit", headers=AUTH).json()[-1]["event"] == "decision_ignorada"
    assert client.get(f"/incidents/{old['id']}", headers=AUTH).json()["status"] == "superseded"
