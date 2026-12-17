FROM python:3.13-slim
# Parches de seguridad que la imagen base aún no incluye.
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && pip uninstall -y pip
COPY agent ./agent
USER 10001
CMD ["uvicorn", "agent.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "8080"]
