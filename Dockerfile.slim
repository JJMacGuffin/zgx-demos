# =============================================================================
# ZGX Demo Suite — Slim Dockerfile (Ollama backend, shared across all demos)
#
# What this is NOT:
#   - No GPU passthrough required in the container
#   - No vLLM, no llama.cpp, no model weights baked in
#   - No NVIDIA base image (saves ~10GB per container)
#
# What this IS:
#   - Tiny Python + FastAPI app (~200MB image)
#   - Talks to Ollama running on the host machine
#   - All inference happens in Ollama, not here
#
# Usage (called from docker-compose.yml, not directly):
#   docker compose up --build
# =============================================================================

FROM python:3.11-slim

# Don't buffer Python output — we want logs to appear immediately
ENV PYTHONUNBUFFERED=1

WORKDIR /app

# Install Python dependencies first (cached layer if requirements don't change)
COPY backend/requirements-slim.txt .
RUN pip install --no-cache-dir -r requirements-slim.txt

# Copy application code
COPY backend/ ./backend/
COPY frontend/ ./frontend/

# Ollama connection — override in docker-compose.yml per demo
ENV OLLAMA_HOST=http://host-gateway:11434
ENV OLLAMA_MODEL=qwen2.5vl:7b
ENV HOST_IP=

EXPOSE 8000

CMD ["uvicorn", "backend.main:app", "--host", "0.0.0.0", "--port", "8000"]
