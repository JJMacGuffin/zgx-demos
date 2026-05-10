# ZGX Demo Suite — Setup Guide

## What you're building

Four AI demo apps running simultaneously, each on its own port, all sharing one AI model running locally via Ollama. Everything lives in its own directory — your existing projects are not touched.

```
~/zgx-demos/               ← created by install.sh
├── slim/                  ← the demo suite (all code, scripts, compose)
│   ├── install.sh         ← run this once
│   ├── start.sh           ← run this daily
│   ├── update.sh          ← pull latest frontend changes
│   ├── uninstall.sh       ← clean removal (leaves Ollama intact)
│   ├── .env               ← change OLLAMA_MODEL here
│   └── docker-compose.yml
└── orig-repos/            ← original repo frontends (cloned by installer)

Ollama (host service — not inside the directory, already on the machine or installed)
└── qwen2.5vl:7b           ← one model, shared by all four demos

Demos:
  http://YOUR-IP:8001  — Drug Interaction
  http://YOUR-IP:8002  — Aircraft Classification
  http://YOUR-IP:8003  — PII Masking
  http://YOUR-IP:8004  — Navy Maritime Surveillance
```

**Requirements:** Ubuntu 22.04 or 24.04, internet connection for initial setup (~5GB model download), sudo access. Nothing else needs to be pre-installed.

---

## First-time setup

Copy `install.sh` to the machine and run it from anywhere:

```bash
chmod +x install.sh
./install.sh
```

To install to a non-default location:

```bash
INSTALL_DIR=~/projects/demo-suite ./install.sh
```

To use a different model:

```bash
OLLAMA_MODEL=llama3.2-vision:11b ./install.sh
```

**What the installer does — in order:**

1. Preflight: checks git, curl, scans ports 8001–8004 for conflicts
2. Docker: installs if missing, verifies daemon + compose plugin if present
3. Ollama: installs if missing, starts if not running
4. Model: pulls the VL model (~5GB), skips if already downloaded
5. Code: clones the slim suite into `~/zgx-demos/slim/`, clones original repos for their frontend HTML, wires frontends into slim backends, writes `.env`
6. Build: builds four container images (~2–4 min), launches, verifies health

**Re-running `install.sh` is safe** — every step checks before acting. Use it to recover from a failed install or to refresh after a system change.

---

## Daily use

All commands run from `~/zgx-demos/slim/`:

```bash
cd ~/zgx-demos/slim

./start.sh           # start all demos
./start.sh --build   # rebuild images first (after code changes)
./update.sh          # pull latest frontend HTML from original repos
./uninstall.sh       # remove containers + images (Ollama untouched)

docker compose down          # stop all
docker compose ps            # check status
docker compose logs -f       # live logs (all)
docker compose logs -f demo-navy   # live logs (one)
docker compose restart demo-pii    # restart one without touching others
```

---

## Swapping the model

Edit `.env` in the slim directory — no compose file editing required:

```bash
cd ~/zgx-demos/slim
echo "OLLAMA_MODEL=llama3.2-vision:11b" > .env
ollama pull llama3.2-vision:11b   # if not already downloaded
docker compose up -d              # restart containers (no rebuild needed)
```

---

## Adding a fifth demo

```bash
cd ~/zgx-demos/slim
mkdir -p new-demo/{backend,frontend}
cp ballistics/backend/ollama_client.py      new-demo/backend/
cp ballistics/backend/requirements-slim.txt new-demo/backend/
cp ballistics/Dockerfile                    new-demo/Dockerfile
touch new-demo/backend/__init__.py

# Write new-demo/backend/main.py (use any existing main.py as a template)
# Copy your frontend HTML into new-demo/frontend/
# Add a service block in docker-compose.yml at port 8005:8000

./start.sh --build
```

---

## Removing everything

```bash
cd ~/zgx-demos/slim
./uninstall.sh
```

Stops containers, removes Docker images for the suite, offers to delete the project directory. Ollama and its models are never touched — they may be shared with other work on the machine.

To also remove Ollama: `sudo systemctl stop ollama && sudo rm $(which ollama)`

---

## Troubleshooting

**Ollama not running**
```bash
sudo systemctl start ollama
# or in a separate terminal: ollama serve
```

**Model missing**
```bash
ollama pull qwen2.5vl:7b
```

**Port already in use**
```bash
sudo lsof -i :8001    # find what's using it
docker compose down   # clear any leftover containers
./start.sh
```

**Container keeps restarting**
```bash
docker compose logs demo-ballistics
# Last few lines show the error
# Most common: Ollama unreachable — verify with: curl http://localhost:11434/api/tags
```

**Docker permission denied**
```bash
sudo usermod -aG docker $USER && newgrp docker
```

**Health check shows degraded**
```bash
curl http://localhost:8001/api/health | python3 -m json.tool
# Check ollama_reachable and model_loaded fields
```

---

## Quick reference

| Task | Command |
|---|---|
| First-time setup | `./install.sh` |
| Start all | `./start.sh` |
| Stop all | `docker compose down` |
| Rebuild + start | `./start.sh --build` |
| Update frontends | `./update.sh` |
| Remove suite | `./uninstall.sh` |
| Stop one demo | `docker compose stop demo-navy` |
| Restart one | `docker compose restart demo-pii` |
| Live logs | `docker compose logs -f` |
| Status | `docker compose ps` |
| Health check | `curl http://localhost:8001/api/health` |
| Change model | Edit `~/zgx-demos/slim/.env`, then `docker compose up -d` |
| List Ollama models | `ollama list` |
| Pull a model | `ollama pull <name>` |

---

*Internal HP ZGX demo tooling — contact curtis.burkhalter@hp.com for questions.*
