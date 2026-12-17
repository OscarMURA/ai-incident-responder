from fastapi.testclient import TestClient

import main


def test_health_and_work():
    client = TestClient(main.app)
    assert client.get("/health").json() == {"status": "ok"}
    assert client.get("/work").status_code == 200
    assert "demo_requests_total" in client.get("/metrics/").text


def test_chaos_disabled_by_default(monkeypatch):
    monkeypatch.delenv("CHAOS_ENABLED", raising=False)
    assert TestClient(main.app).post("/chaos/hang").status_code == 404
    assert main.app.state.hung is False


def test_chaos_hangs_requests(monkeypatch):
    monkeypatch.setenv("CHAOS_ENABLED", "1")
    monkeypatch.setattr(main, "HANG_SECONDS", 0)
    client = TestClient(main.app)
    try:
        assert client.post("/chaos/hang").json() == {"hung": True}
        assert main.app.state.hung is True
    finally:
        main.app.state.hung = False
