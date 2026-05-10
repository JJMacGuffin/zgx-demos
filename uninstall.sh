#!/usr/bin/env bash
# =============================================================================
# ZGX Demo Suite — uninstall.sh
#
# Removes:
#   - All four running demo containers
#   - Docker images built for this suite (the slim ~200MB ones)
#   - Optionally: the project directory itself
#
# Does NOT touch:
#   - Ollama or any downloaded models (shared with other work)
#   - Docker itself
#   - Any other Docker containers or images on this machine
#   - The original repos cloned in orig-repos/
#
# Run from the repo directory:
#   cd ~/projects/zgx-demos
#   ./uninstall.sh
# =============================================================================

set -e

SLIM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${GREEN}  ✓ $1${NC}"; }
warn() { echo -e "${YELLOW}  ⚠ $1${NC}"; }
info() { echo -e "  → $1"; }

echo ""
echo "  ZGX Demo Suite — Uninstall"
echo ""
echo "  This will stop and remove the four demo containers and their"
echo "  Docker images. Ollama and models are NOT affected."
echo ""
read -rp "  Continue? [y/N] " ans
[[ "$ans" =~ ^[Yy]$ ]] || { echo "  Aborted."; exit 0; }
echo ""

cd "$SLIM_DIR"

# Stop and remove containers
if docker compose ps -q 2>/dev/null | grep -q .; then
  info "Stopping and removing containers..."
  docker compose down
  ok "Containers removed"
else
  ok "No running containers to stop"
fi

# Remove the Docker images built for this suite
IMAGES=(demo-healthcare demo-ballistics demo-pii demo-navy)
for img in "${IMAGES[@]}"; do
  # docker compose names images as <project>-<service> or just <service>
  # Try both naming patterns
  for candidate in "$img" "slim-$img" "zgx-demos-$img" "zgx-slim-demos-$img"; do
    if docker image inspect "$candidate" &>/dev/null 2>&1; then
      info "Removing image: $candidate"
      docker rmi "$candidate" 2>/dev/null || true
    fi
  done
done

# Remove any dangling images left from builds
DANGLING=$(docker images -f "dangling=true" -q 2>/dev/null)
if [ -n "$DANGLING" ]; then
  info "Removing dangling build cache images..."
  docker rmi $DANGLING 2>/dev/null || true
fi

ok "Docker images cleaned up"

# Offer to remove the project directory
echo ""
echo "  Project directory: $SLIM_DIR"
read -rp "  Delete the project directory too? (keeps orig-repos) [y/N] " ans
if [[ "$ans" =~ ^[Yy]$ ]]; then
  PARENT="$(dirname "$SLIM_DIR")"
  cd "$PARENT"
  rm -rf "$SLIM_DIR"
  ok "Project directory removed"
  echo ""
  echo "  To reinstall: clone the repo and run ./install.sh"
else
  ok "Project directory kept at $SLIM_DIR"
  echo "  To restart: cd $SLIM_DIR && ./start.sh --build"
fi

echo ""
echo -e "${GREEN}  Done. Ollama and all models are untouched.${NC}"
echo ""
