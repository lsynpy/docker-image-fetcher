# docker-image-fetcher

Fetch Docker images through GitHub Actions when `docker.io` / `ghcr.io` is unreachable from your network (e.g. mainland China). The pull happens on a GitHub runner overseas; only a compressed tar is downloaded locally.

## Why this design

The bottleneck for mainland China is not the pull — it is bringing the bytes back:

| Storage | Download path | Measured speed |
|---|---|---|
| Actions artifact | `productionresultssa*.blob.core.windows.net` (Azure blob) | ~52 KB/s |
| GitHub Release | `objects.githubusercontent.com` (CDN) | 5.7–10 MB/s |

**~100x difference.** Switching proxy nodes does not help — the bottleneck is the Azure blob domain itself. So the workflow publishes images to a **GitHub Release** (fast CDN) and keeps the artifact only as a backup. `fetch.sh` always tries the Release first.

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

The script triggers the workflow, waits for it, downloads from the Release (falling back to the artifact only if no Release exists), verifies SHA-256 checksums, reassembles split archives, runs `docker load`, and cleans up.

Archives larger than 1800 MiB are split into `.tar.gz.partNN` files with a `.tar.gz.sha256` manifest, because GitHub Release assets are capped at 2 GiB. `fetch.sh` handles this automatically.

## Manual usage

1. Go to Actions → "Fetch Docker image" → Run workflow
2. Fill images (comma separated) and choose architecture
3. When the run finishes, open the Release named `images-<run_id>` and download all `.tar.gz*` files
4. Verify with `sha256sum -c *.tar.gz.sha256` (or `shasum -a 256 -c *.tar.gz.sha256` on macOS)
5. If `.tar.gz.partNN` files exist, concatenate them: `cat *.tar.gz.part* > image.tar.gz`
6. `docker load -i image.tar.gz`

Do **not** download from the artifact unless the Release is missing — it is roughly 100x slower from mainland China.

## Optional: Docker Hub login

To lift the anonymous pull rate limit, add repository secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`. Public images work without them.

## Notes

- Release assets and artifacts are both retained; the Release is the fast path.
- Images whose compressed tar exceeds ~12 GB may exceed the runner's free disk space; such images should be pulled directly.
- Works with any registry the runner can reach: Docker Hub, ghcr.io, gcr.io, quay.io.
