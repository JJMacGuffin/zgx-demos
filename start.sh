#!/usr/bin/env bash
# =============================================================================
# ZGX Demo Suite — start.sh
# Run this from ~/zgx-demos/slim/ after the first install.
# =============================================================================

set -e

SLIM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OLLAMA_MODEL="${OLLAMA_MODEL:-$(grep OLLAMA_MODEL "$SLIM_DIR/.env" 2>/dev/null | cut -d= -f2 || echo "nemotron3:33b")}"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${GREEN}  ✓ $1${NC}"; }
warn() { echo -e "${YELLOW}  ⚠ $1${NC}"; }
info() { echo -e "  → $1"; }
fail() { echo -e "${RED}  ✗ $1${NC}"; exit 1; }

echo ""

# ── Ollama ────────────────────────────────────────────────────────────────────
if ! curl -s http://localhost:11434/api/tags &>/dev/null; then
  warn "Ollama not running — attempting to start..."
  if systemctl list-units --type=service 2>/dev/null | grep -q ollama; then
    sudo systemctl start ollama && sleep 3
  else
    nohup ollama serve > /tmp/ollama.log 2>&1 & sleep 3
  fi
  if ! curl -s http://localhost:11434/api/tags &>/dev/null; then
    fail "Ollama isn't responding. Run 'ollama serve' in a separate terminal."
  fi
fi
ok "Ollama is running"

# ── Model check ───────────────────────────────────────────────────────────────
if ! curl -s http://localhost:11434/api/tags | grep -q "\"$OLLAMA_MODEL\""; then
  warn "Model '$OLLAMA_MODEL' not found in Ollama"
  echo ""
  echo "  Pull it with:  ollama pull $OLLAMA_MODEL"
  echo "  Or change the model in .env and restart."
  echo ""
  exit 1
fi
ok "Model '$OLLAMA_MODEL' is loaded"

# ── Port conflict check ───────────────────────────────────────────────────────
CONFLICT=0
for port in 8001 8002 8003 8004; do
  # Skip if it's one of our own containers already on that port
  if ss -tlnH 2>/dev/null | grep -q ":${port} "; then
    OWNER=$(docker compose ps --format "{{.Name}} {{.Ports}}" 2>/dev/null | grep ":${port}->" | awk '{print $1}' || true)
    if [ -z "$OWNER" ]; then
      warn "Port $port is in use by something other than this suite"
      CONFLICT=1
    fi
  fi
done
[ "$CONFLICT" -eq 1 ] && warn "Some demos may not start — check port conflicts above"

# ── Build flag ────────────────────────────────────────────────────────────────
BUILD_FLAG=""
if [[ "$1" == "--build" ]]; then
  BUILD_FLAG="--build"
  info "Rebuilding images before start..."
fi

# ── Launch ────────────────────────────────────────────────────────────────────
info "Starting demo containers..."
cd "$SLIM_DIR"
docker compose up -d $BUILD_FLAG
sleep 5

# ── Detect IP ─────────────────────────────────────────────────────────────────
HOST_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}')
[ -z "$HOST_IP" ] && HOST_IP=$(hostname -I | awk '{print $1}')
[ -z "$HOST_IP" ] && HOST_IP="localhost"

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "    ZGX Demo Suite — Running"
echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "    Healthcare / Drug Interaction      http://${HOST_IP}:8001"
echo "    Ballistics / Aircraft ID           http://${HOST_IP}:8002"
echo "    PII Masking                        http://${HOST_IP}:8003"
echo "    Navy Maritime Surveillance         http://${HOST_IP}:8004"
echo ""
echo "    Model: $OLLAMA_MODEL  (change in .env)"
echo ""
echo "    docker compose logs -f     — live logs"
echo "    docker compose ps          — status"
echo "    docker compose down        — stop all"
echo "    ./update.sh                — pull latest frontends"
echo "    ./uninstall.sh             — remove suite"
echo ""
echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
