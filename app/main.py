"""API de demostración: hace algo trivial y puede "colgarse" a propósito."""
import asyncio
import logging
import os

from fastapi import FastAPI, HTTPException, Request
from prometheus_client import Counter, make_asgi_app

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("demo-api")

REQUESTS = Counter("demo_requests_total", "Peticiones atendidas", ["path"])
HANG_SECONDS = 60

app = FastAPI(title="demo-api")
app.state.hung = False
app.mount("/metrics", make_asgi_app())


@app.middleware("http")
async def maybe_hang(request: Request, call_next):
    if app.state.hung and not request.url.path.startswith("/chaos"):
        log.error("worker sin respuesta: %s bloqueada esperando un recurso", request.url.path)
        await asyncio.sleep(HANG_SECONDS)
    return await call_next(request)


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/work")
async def work():
    REQUESTS.labels(path="/work").inc()
    return {"result": sum(range(1000))}


@app.post("/chaos/hang")
async def hang():
    """Solo existe si CHAOS_ENABLED=1. El estado vive en memoria: reiniciar lo limpia."""
    if os.getenv("CHAOS_ENABLED") != "1":
        raise HTTPException(404)
    app.state.hung = True
    log.warning("pool de workers agotado; las peticiones dejan de completarse")
    return {"hung": True}
