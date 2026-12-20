# docker-image-fetcher

Fetch Docker images through GitHub Actions when `docker.io` / `ghcr.io` is unreachable from your network (e.g. mainland China). The pull happens on a GitHub runner overseas; only a compressed tar is downloaded locally.

## Why

Domestic registry mirrors are often unreliable, and Docker blob downloads redirect to `cloudfront` which may be blocked. This tool moves the `docker pull` to a GitHub runner and brings back a single `tar.gz`, which is far more reliable to download than a layered registry session.

## Usage

```bash
./fetch.sh postgres:16 redis:7-alpine clickhouse/clickhouse-server:26.1.3.52
```

Options:

```bash
./fetch.sh --arch linux/arm64 alpine:latest
```

- `--arch`: `linux/amd64` (default), `linux/arm64`, `linux/arm/v7`
- `--repo`: override the source repository (default `lsynpy/docker-image-fetcher`)

The script triggers the workflow, waits for it, downloads the artifact, runs `docker load`, and cleans up.

## Manual usage

1. Go to Actions → "Fetch Docker image" → Run workflow
2. Fill images (comma separated) and choose architecture
3. Download the `docker-images` artifact when the run finishes
4. `unzip docker-images.zip && docker load -i *.tar.gz`

## Optional: Docker Hub login

To lift the anonymous pull rate limit, add repository secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`. Public images work without them.

## Notes

- Artifacts are retained for 7 days.
- Images larger than ~5 GB may exceed GitHub Actions limits; such images should be pulled directly.
- Works with any registry the runner can reach: Docker Hub, ghcr.io, gcr.io, quay.io.
