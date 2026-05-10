#!/usr/bin/env bash
# =============================================================================
# ZGX Demo Suite — update.sh
#
# Pulls the latest frontend HTML from the original repos and hot-reloads
# the running containers. No rebuild, no downtime.
#
# Run from the slim project directory:
#   cd ~/zgx-demos/slim
#   ./update.sh
# =============================================================================

set -e

SLIM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIG_DIR="$(dirname "$SLIM_DIR")/orig-repos"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
ok()   { echo -e "${GREEN}  ✓ $1${NC}"; }
warn() { echo -e "${YELLOW}  ⚠ $1${NC}"; }
info() { echo -e "  → $1"; }

echo ""
echo "  ZGX Demo Suite — Frontend Update"
echo ""

# Check orig-repos exist
if [ ! -d "$ORIG_DIR" ]; then
  echo "  Original repos not found at $ORIG_DIR"
  echo "  Run install.sh first to set up the directory structure."
  exit 1
fi

# Pull latest from each original repo
for demo in healthcare ballistics pii navy; do
  dest="$ORIG_DIR/$demo"
  if [ -d "$dest/.git" ]; then
    info "Updating $demo frontend..."
    git -C "$dest" pull --quiet
  else
    warn "$demo repo missing at $dest — skipping"
  fi
done

# Copy updated frontends into slim structure
info "Copying updated frontends..."
for demo in healthcare ballistics pii navy; do
  src="$ORIG_DIR/$demo/frontend"
  dst="$SLIM_DIR/$demo/frontend"
  if [ -d "$src" ]; then
    rm -rf "$dst"
    cp -r "$src" "$dst"
  fi
done

# Copy sample images too (in case new ones were added)
for demo in ballistics navy; do
  src="$ORIG_DIR/$demo/sample-images"
  dst="$SLIM_DIR/$demo/sample-images"
  [ -d "$src" ] && { rm -rf "$dst"; cp -r "$src" "$dst"; }
done

ok "Frontends updated"

# FastAPI serves frontend files from disk — containers pick up changes
# on the next request without restart because the frontend dir is baked
# into the image at build time. We need to rebuild to reflect updates.
echo ""
info "Rebuilding containers to apply frontend changes..."
cd "$SLIM_DIR"
docker compose up -d --build --no-deps

echo ""
ok "Update complete — all demos are running the latest frontend"
echo ""
