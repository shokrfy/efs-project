#!/usr/bin/env bash
#
# verify-share.sh
#
# This script verifies that an EFS (or other) shared mount directory
# is accessible and contains expected files. It:
#   - Checks that the directory exists.
#   - Checks that it is a mount point.
#   - Lists files in the directory.
#   - Prints contents of any hello-*.txt files.
#
# EXIT CODES:
#   0 = Success (directory exists, is a mount, and files listed)
#   1 = Fatal error (missing directory, not a mount, or other failure)
#   2 = Directory is a mount but no hello-*.txt files were found
#
# PARAMETERS:
#   --mount-dir <MOUNT_DIR>   (required if MOUNT_DIR env var not set)
#
# USAGE EXAMPLES:
#
#   sudo bash verify-share.sh --mount-dir "/mnt/efs-demo"
#
#   export MOUNT_DIR="/mnt/efs-demo"
#   sudo bash verify-share.sh
#

set -euo pipefail

MOUNT_DIR="${MOUNT_DIR:-}"

function usage() {
  echo "Usage: $0 --mount-dir <MOUNT_DIR>" >&2
  exit 1
}

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mount-dir)
      MOUNT_DIR="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      ;;
  esac
done

if [[ -z "$MOUNT_DIR" ]]; then
  echo "Error: --mount-dir is required (or set MOUNT_DIR env var)." >&2
  usage
fi

function log() {
  echo "[verify-share] $*"
}

function die() {
  echo "[verify-share] ERROR: $*" >&2
  exit 1
}

log "Verifying shared mount at: $MOUNT_DIR"

# Check directory existence
if [[ ! -d "$MOUNT_DIR" ]]; then
  die "Directory $MOUNT_DIR does not exist."
fi

# Check mount point
if ! mountpoint -q "$MOUNT_DIR"; then
  die "Directory $MOUNT_DIR is not a mount point. Is EFS (or NFS) mounted?"
fi

log "$MOUNT_DIR is a mount point."

# List files
log "Listing files in $MOUNT_DIR:"
sudo ls -l "$MOUNT_DIR" || die "Failed to list directory."

# Print hello-*.txt files if present
HELLO_FILES=( "$MOUNT_DIR"/hello-*.txt )

if ls "${HELLO_FILES[@]}" >/dev/null 2>&1; then
  log "Found hello-*.txt files. Printing contents:"
  for f in "${HELLO_FILES[@]}"; do
    if [[ -f "$f" ]]; then
      echo "---- $f ----"
      sudo cat "$f"
      echo "------------"
    fi
  done
  log "verify-share.sh completed successfully."
  exit 0
else
  log "No hello-*.txt files found in $MOUNT_DIR. Directory is mounted but test files are missing."
  exit 2
fi


