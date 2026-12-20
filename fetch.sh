#!/usr/bin/env bash
# Fetch Docker images through GitHub Actions and load them locally.
# Usage: ./fetch.sh [--arch linux/amd64] IMAGE [IMAGE ...]
set -euo pipefail

REPO="${GH_REPO:-lsynpy/docker-image-fetcher}"
WORKFLOW="fetch.yml"
ARCH="linux/amd64"

while [ $# -gt 0 ]; do
  case "$1" in
    --arch) ARCH="$2"; shift 2 ;;
    --repo) REPO="$2"; shift 2 ;;
    *) break ;;
  esac
done

if [ $# -eq 0 ]; then
  echo "Usage: $0 [--arch linux/amd64] IMAGE [IMAGE ...]" >&2
  exit 1
fi

IMAGES="$*"
echo "==> Triggering workflow: $IMAGES ($ARCH)"

# Record the latest run id before triggering so we can find ours reliably.
BEFORE=$(gh run list --repo "$REPO" --workflow "$WORKFLOW" --limit 1 --json databaseId --jq '.[0].databaseId // 0')

gh workflow run "$WORKFLOW" --repo "$REPO" \
  -f images="$IMAGES" -f arch="$ARCH"

echo "==> Waiting for run to appear..."
RUN_ID=""
for _ in $(seq 1 30); do
  RUN_ID=$(gh run list --repo "$REPO" --workflow "$WORKFLOW" --limit 1 --json databaseId --jq '.[0].databaseId // 0')
  if [ "$RUN_ID" != "$BEFORE" ] && [ "$RUN_ID" != "0" ]; then break; fi
  sleep 2
done
[ -z "$RUN_ID" ] && { echo "Could not find the new run" >&2; exit 1; }

echo "==> Waiting for run $RUN_ID to complete..."
gh run watch "$RUN_ID" --repo "$REPO" --exit-status >/dev/null

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> Downloading artifact..."
gh run download "$RUN_ID" --repo "$REPO" --name docker-images --dir "$WORK_DIR"

echo "==> Loading images..."
for tar in "$WORK_DIR"/*.tar.gz; do
  [ -e "$tar" ] || continue
  echo "  loading $(basename "$tar")"
  docker load -i "$tar"
done

echo "==> Done"
docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | head -20
