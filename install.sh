#!/usr/bin/env bash
# =============================================================================
# ZGX Demo Suite — Bootstrap Installer
#
# This is a standalone script. Drop it anywhere and run it.
# It creates the entire project directory, sets everything up,
# and launches all four demos. Your existing projects are not touched.
#
# Usage (from any directory):
#   curl -O https://your-host/install.sh   # or copy it anywhere
#   chmod +x install.sh
#   ./install.sh
#
# To install to a custom location:
#   INSTALL_DIR=~/my-demos ./install.sh
#
# What it creates:
#   ~/zgx-demos/
#   ├── slim/          ← the demo suite (backends, compose, scripts)
#   └── orig-repos/    ← cloned originals (frontends pulled from here)
# =============================================================================

set -e

# =============================================================================
# Configuration — override with environment variables if needed
# =============================================================================
INSTALL_DIR="${INSTALL_DIR:-$HOME/zgx-demos}"
SLIM_DIR="$INSTALL_DIR/slim"
ORIG_DIR="$INSTALL_DIR/orig-repos"
OLLAMA_MODEL="${OLLAMA_MODEL:-nemotron3:33b}"
SLIM_REPO="${SLIM_REPO:-https://github.com/JJMacGuffin/zgx-demos}"

# Ports used by the demo suite — checked for conflicts before launch
DEMO_PORTS=(8001 8002 8003 8004)

# =============================================================================
# Terminal helpers
# =============================================================================
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; BOLD='\033[1m'; NC='\033[0m'

ok()     { echo -e "${GREEN}  ✓ $1${NC}"; }
warn()   { echo -e "${YELLOW}  ⚠ $1${NC}"; }
info()   { echo -e "  → $1"; }
fail()   { echo -e "${RED}  ✗ $1${NC}"; echo ""; exit 1; }
header() { echo ""; echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; echo -e "${BOLD}  $1${NC}"; echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }
slim_code_present() { [ -f "$1/docker-compose.yml" ] && [ -f "$1/ballistics/backend/main.py" ]; }

# =============================================================================
# Banner
# =============================================================================
echo ""
echo -e "${BOLD}  ZGX Demo Suite — Bootstrap Installer${NC}"
echo "  Demos will be installed to: $SLIM_DIR"
echo "  Model: $OLLAMA_MODEL"
echo ""
echo "  This will NOT affect any existing Docker projects or containers."
echo "  Ollama and its models are shared if already installed."
echo ""

# =============================================================================
# STEP 1 — Preflight checks
# =============================================================================
header "Step 1 of 6 — Preflight"

# OS check
if ! grep -qiE "ubuntu|debian|linuxmint" /etc/os-release 2>/dev/null; then
  warn "Non-Ubuntu/Debian/Mint OS detected — some package steps may differ"
fi

# git
if ! command -v git &>/dev/null; then
  info "git not found — installing..."
  sudo apt-get update -qq && sudo apt-get install -y -qq git
fi
ok "git is available"

# curl
if ! command -v curl &>/dev/null; then
  info "curl not found — installing..."
  sudo apt-get update -qq && sudo apt-get install -y -qq curl
fi
ok "curl is available"

# Port conflict check
CONFLICT=0
for port in "${DEMO_PORTS[@]}"; do
  if ss -tlnH 2>/dev/null | grep -q ":${port} " || \
     lsof -iTCP:"$port" -sTCP:LISTEN &>/dev/null 2>&1; then
    warn "Port $port is already in use — a demo will fail to start"
    CONFLICT=1
  fi
done
if [ "$CONFLICT" -eq 0 ]; then
  ok "Ports 8001–8004 are all free"
else
  echo ""
  echo "  To find what's using a port:  sudo lsof -i :8001"
  echo "  Or change ports in:           $SLIM_DIR/docker-compose.yml"
  echo ""
  read -rp "  Continue anyway? [y/N] " ans
  [[ "$ans" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 0; }
fi

# Create install directory structure — isolated from everything else
mkdir -p "$INSTALL_DIR"
if slim_code_present "$SLIM_DIR" 2>/dev/null || [ -d "$SLIM_DIR/.git" ]; then
  warn "Slim demo suite already exists at $SLIM_DIR"
  read -rp "  Re-use it? Existing code will be refreshed. [y/N] " ans
  [[ "$ans" =~ ^[Yy]$ ]] || { echo "Aborted. Set INSTALL_DIR to a different path and re-run."; exit 0; }
else
  mkdir -p "$SLIM_DIR"
  ok "Install directory ready at $SLIM_DIR"
fi

# =============================================================================
# STEP 2 — Docker
# =============================================================================
header "Step 2 of 6 — Docker"

install_docker() {
  info "Installing Docker from Docker's official repo (not the Ubuntu snap)..."
  sudo apt-get update -qq
  sudo apt-get install -y -qq ca-certificates curl gnupg lsb-release
  sudo install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
    | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg 2>/dev/null
  sudo chmod a+r /etc/apt/keyrings/docker.gpg
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu \
$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" \
    | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
  sudo apt-get update -qq
  sudo apt-get install -y -qq \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  ok "Docker installed"
}

if command -v docker &>/dev/null; then
  ok "Docker already installed ($(docker --version | awk '{print $3}' | tr -d ','))"
  if ! docker info &>/dev/null 2>&1; then
    info "Docker daemon not running — starting..."
    sudo systemctl start docker && sleep 2
  fi
  if ! docker compose version &>/dev/null 2>&1; then
    info "docker compose plugin missing — installing..."
    sudo apt-get install -y -qq docker-compose-plugin
  fi
  ok "Docker daemon is running"
  ok "docker compose is available"
else
  install_docker
fi

# Add user to docker group if needed (avoids sudo on every docker call)
if ! groups "$USER" | grep -q docker; then
  info "Adding $USER to docker group..."
  sudo usermod -aG docker "$USER"
  # Re-exec under new group so remaining steps work without logout
  exec sg docker "$0" "$@"
fi

# Smoke test — pulls a tiny image, verifies everything is wired up
if ! docker run --rm hello-world &>/dev/null 2>&1; then
  fail "Docker smoke test failed. Run 'docker run hello-world' manually to see the error."
fi
ok "Docker smoke test passed"

# =============================================================================
# STEP 3 — Ollama
# =============================================================================
header "Step 3 of 6 — Ollama"

if command -v ollama &>/dev/null; then
  ok "Ollama already installed ($(ollama --version 2>/dev/null | head -1 | xargs))"
else
  info "Installing Ollama..."
  curl -fsSL https://ollama.com/install.sh | sh
  ok "Ollama installed"
fi

# Start if not running
if ! curl -s http://localhost:11434/api/tags &>/dev/null; then
  info "Starting Ollama..."
  if systemctl list-units --type=service 2>/dev/null | grep -q ollama; then
    sudo systemctl start ollama
  else
    nohup ollama serve > /tmp/ollama.log 2>&1 &
  fi
  for i in $(seq 1 20); do
    curl -s http://localhost:11434/api/tags &>/dev/null && break
    sleep 1
  done
fi

if ! curl -s http://localhost:11434/api/tags &>/dev/null; then
  fail "Ollama isn't responding on :11434. Try running 'ollama serve' in a separate terminal."
fi
ok "Ollama is running"

# =============================================================================
# STEP 4 — Pull the VL model
# =============================================================================
header "Step 4 of 6 — AI Model"

if curl -s http://localhost:11434/api/tags | grep -q "\"$OLLAMA_MODEL\""; then
  ok "Model '$OLLAMA_MODEL' already present — skipping download"
else
  info "Pulling '$OLLAMA_MODEL' (~5GB). This is the slow part — grab a coffee..."
  ollama pull "$OLLAMA_MODEL"
  ok "Model '$OLLAMA_MODEL' ready"
fi

# =============================================================================
# STEP 5 — Get the slim demo code
# =============================================================================
header "Step 5 of 6 — Demo Code"

SCRIPT_SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"


if slim_code_present "$SLIM_DIR"; then
  # Already have real code in the target — try a git pull if it's a repo,
  # otherwise just leave it (local copy from zip, no remote to pull from)
  if [ -d "$SLIM_DIR/.git" ]; then
    info "Slim demo repo already present — pulling latest..."
    git -C "$SLIM_DIR" pull --quiet && ok "Slim code updated" || warn "git pull failed — continuing with existing code"
  else
    ok "Slim code already present at $SLIM_DIR"
  fi
elif slim_code_present "$SCRIPT_SOURCE_DIR"; then
  # Script is sitting next to the slim code (distributed as zip) — copy it in
  info "Copying slim code from script directory ($SCRIPT_SOURCE_DIR)..."
  mkdir -p "$SLIM_DIR"
  # rsync preferred (preserves structure cleanly), cp -r as fallback
  if command -v rsync &>/dev/null; then
    rsync -a --exclude='.git' "$SCRIPT_SOURCE_DIR/" "$SLIM_DIR/"
  else
    cp -r "$SCRIPT_SOURCE_DIR/." "$SLIM_DIR/"
  fi
  ok "Slim code copied"
else
  # Nothing local — attempt clone from remote
  info "Cloning slim demo suite from $SLIM_REPO..."
  if git clone --quiet "$SLIM_REPO" "$SLIM_DIR" 2>/dev/null; then
    # Verify the clone actually had content (guard against empty repo)
    if slim_code_present "$SLIM_DIR"; then
      ok "Slim code cloned"
    else
      fail "Repository at $SLIM_REPO cloned but appears empty. Distribute install.sh alongside the project zip and re-run."
    fi
  else
    fail "Could not clone $SLIM_REPO. Distribute install.sh alongside the project zip and re-run."
  fi
fi

# Clone/update original repos for their frontends
mkdir -p "$ORIG_DIR"

clone_or_update() {
  local name="$1" url="$2"
  local dest="$ORIG_DIR/$name"
  if [ -d "$dest/.git" ]; then
    info "$name already cloned — pulling latest frontend..."
    git -C "$dest" pull --quiet
  else
    info "Cloning $name..."
    git clone --quiet --depth 1 "$url" "$dest"
  fi
}

clone_or_update "healthcare" "https://github.com/curtburk/healthcare-pharmacy-containerized-docker.git"
clone_or_update "ballistics" "https://github.com/curtburk/Fed-air-ballistics-identification-containerized.git"
clone_or_update "pii"        "https://github.com/curtburk/pii-demo-containerized-docker.git"
clone_or_update "navy"       "https://github.com/curtburk/Fed-Navy-containerized-docker.git"

ok "All repos ready"

# Copy frontends and sample images into slim structure
info "Wiring frontends into slim backends..."
for demo in healthcare ballistics pii navy; do
  src="$ORIG_DIR/$demo/frontend"
  dst="$SLIM_DIR/$demo/frontend"
  # Guarantee the parent demo directory exists even if slim code was empty
  mkdir -p "$SLIM_DIR/$demo/backend" "$SLIM_DIR/$demo/frontend"
  if [ -d "$src" ]; then
    rm -rf "$dst" && cp -r "$src" "$dst"
  else
    warn "Frontend missing for $demo — UI will be blank until fixed"
  fi
done
for demo in ballistics navy; do
  src="$ORIG_DIR/$demo/sample-images"
  dst="$SLIM_DIR/$demo/sample-images"
  [ -d "$src" ] && { rm -rf "$dst"; cp -r "$src" "$dst"; }
done
ok "Frontends wired"

# Write .env so model can be swapped without editing docker-compose.yml
if [ ! -f "$SLIM_DIR/.env" ]; then
  echo "OLLAMA_MODEL=$OLLAMA_MODEL" > "$SLIM_DIR/.env"
  ok ".env created (OLLAMA_MODEL=$OLLAMA_MODEL)"
else
  ok ".env already exists — keeping existing model setting"
fi

# =============================================================================
# STEP 6 — First build and launch
# =============================================================================
header "Step 6 of 6 — Build and Launch"

cd "$SLIM_DIR"
chmod +x start.sh update.sh uninstall.sh 2>/dev/null || true

HOST_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}')
[ -z "$HOST_IP" ] && HOST_IP=$(hostname -I | awk '{print $1}')
[ -z "$HOST_IP" ] && HOST_IP="localhost"
export HOST_IP

info "Building container images (2–4 min first time)..."
docker compose up -d --build

info "Waiting for health checks..."
sleep 10

# Verify all four came up
ALL_HEALTHY=1
for port in "${DEMO_PORTS[@]}"; do
  if curl -s "http://localhost:${port}/api/health" | grep -q '"status"'; then
    ok "Demo on port $port is responding"
  else
    warn "Demo on port $port not responding yet (may still be starting)"
    ALL_HEALTHY=0
  fi
done

# =============================================================================
# Done
# =============================================================================
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  Setup complete${NC}"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo "  Healthcare / Drug Interaction      http://${HOST_IP}:8001"
echo "  Ballistics / Aircraft ID           http://${HOST_IP}:8002"
echo "  PII Masking                        http://${HOST_IP}:8003"
echo "  Navy Maritime Surveillance         http://${HOST_IP}:8004"
echo ""
echo "  Project lives at:  $SLIM_DIR"
echo ""
echo "  Daily commands (run from $SLIM_DIR):"
echo "    ./start.sh          — start all demos"
echo "    ./update.sh         — pull latest frontend changes"
echo "    ./uninstall.sh      — remove containers and images (keeps Ollama)"
echo "    docker compose down — stop all"
echo ""
if [ "$ALL_HEALTHY" -eq 0 ]; then
  echo -e "  ${YELLOW}⚠ One or more demos didn't pass the health check yet.${NC}"
  echo "  Wait 30 seconds and check: docker compose ps"
  echo "  Logs: docker compose logs -f  (from $SLIM_DIR)"
  echo ""
fi
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
