#!/usr/bin/env bash
# Smoke test for the rclone-mount image.
# Called by .github/workflows/docker.yml with the locally built image as $1.
# Mounts a local directory through rclone (FUSE) using the image's start.sh
# and checks that a test file is visible at the mount point.
set -euo pipefail

IMAGE="$1"
NAME="smoke-test-$$"
WORKDIR="$(mktemp -d)"

cleanup() {
  echo "--- container logs ---"
  docker logs "$NAME" 2>&1 | tail -n 30 || true
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

echo "Checking rclone binary..."
docker run --rm --entrypoint /usr/sbin/rclone "$IMAGE" version \
  || { echo "FAIL: rclone does not run"; exit 1; }

mkdir -p "$WORKDIR/config" "$WORKDIR/source"
printf '[smoke]\ntype = local\n' > "$WORKDIR/config/.rclone.conf"
echo "hello from smoke test" > "$WORKDIR/source/smoke.txt"

echo "Starting container with FUSE mount..."
docker run -d --name "$NAME" \
  --cap-add SYS_ADMIN --device /dev/fuse --security-opt apparmor:unconfined \
  -e RemotePath="smoke:/source" -e MountPoint="/mnt/smoke" \
  -v "$WORKDIR/config:/config" -v "$WORKDIR/source:/source:ro" \
  "$IMAGE" >/dev/null

for _ in $(seq 1 30); do
  if docker exec "$NAME" cat /mnt/smoke/smoke.txt 2>/dev/null | grep -q "hello from smoke test"; then
    echo "OK:   test file visible through rclone mount"
    echo "Smoke test passed."
    exit 0
  fi
  sleep 1
done

echo "FAIL: test file not visible at /mnt/smoke"
exit 1
