#!/usr/bin/env bash
# Fetch Docker images through GitHub Actions and load them locally.
# Downloads from a GitHub Release (fast in mainland China) when available,
# otherwise falls back to the Actions artifact.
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

BEFORE=$(gh run list --repo "$REPO" --workflow "$WORKFLOW" --limit 1 --json databaseId --jq '.[0].databaseId // 0')
gh workflow run "$WORKFLOW" --repo "$REPO" -f images="$IMAGES" -f arch="$ARCH"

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

# Prefer Release assets: they are served from a CDN reachable directly in China.
# Use curl with resume + stall timeout; `gh release download` can hang on >2 GiB assets.
TAG="images-${RUN_ID}"
GH_TOKEN_VAL=$(gh auth token)
echo "==> Downloading from Release $TAG..."
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  while IFS=' ' read -r name url; do
    [ -n "$name" ] || continue
    echo "  downloading $name"
    ok=0
    for _ in 1 2 3 4 5; do
      if curl -fsSL -C - --retry 3 --retry-delay 2 \
           --speed-limit 50000 --speed-time 30 \
           -H "Accept: application/octet-stream" \
           -H "Authorization: Bearer $GH_TOKEN_VAL" \
           -o "$WORK_DIR/$name" "$url"; then
        ok=1
        break
      fi
    done
    [ "$ok" -eq 1 ] || { echo "Failed to download $name" >&2; exit 1; }
  done < <(gh release view "$TAG" --repo "$REPO" --json assets --jq '.assets[] | "\(.name) \(.url)"')
else
  echo "==> Release not found, falling back to artifact..."
  gh run download "$RUN_ID" --repo "$REPO" --name docker-images --dir "$WORK_DIR"
fi

echo "==> Verifying checksums..."
for sha in "$WORK_DIR"/*.tar.gz.sha256; do
  [ -e "$sha" ] || continue
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$WORK_DIR" && sha256sum -c "$(basename "$sha")")
  else
    (cd "$WORK_DIR" && shasum -a 256 -c "$(basename "$sha")")
  fi
done

echo "==> Reassembling split archives..."
for part in "$WORK_DIR"/*.tar.gz.part*; do
  [ -e "$part" ] || continue
  base="${part%%.part*}"
  cat "$base".part* > "$base"
  rm -f "$base".part*
done

echo "==> Loading images..."
for tar in "$WORK_DIR"/*.tar.gz; do
  [ -e "$tar" ] || continue
  echo "  loading $(basename "$tar")"
  docker load -i "$tar"
done

echo "==> Done"
docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | head -20
