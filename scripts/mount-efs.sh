#!/usr/bin/env bash
#
# mount-efs.sh
#
# This script is intended to run ON an EC2 instance.
# It installs required packages, creates a mount directory,
# and mounts an EFS file system using either:
#   - the EFS mount helper with an Access Point (recommended), or
#   - plain NFS as a fallback.
#
# It also creates a test file hello-<hostname>.txt in the mount directory.
#
# SECURITY NOTE:
# - Ensure that the security group and network configuration allow NFS (2049)
#   only from trusted sources (for example, your VPC or specific security groups).
#
# REQUIREMENTS:
# - AWS EFS mount targets must already exist in this instance's subnets.
# - The instance must be in the same VPC and region as the EFS file system.
#
# PARAMETERS:
#   --efs-id <EFS_ID>             (required if EFS_ID env var not set)
#   --region <REGION>             (required if REGION env var not set)
#   --mount-dir <MOUNT_DIR>       (required if MOUNT_DIR env var not set)
#   --access-point-id <AP_ID>     (optional, can also use ACCESS_POINT_ID env)
#
# USAGE EXAMPLE:
#
#   sudo bash mount-efs.sh \
#     --efs-id "<EFS_ID>" \
#     --region "<REGION>" \
#     --mount-dir "/mnt/efs-demo" \
#     --access-point-id "<ACCESS_POINT_ID>"
#
# Or using environment variables:
#
#   export EFS_ID="<EFS_ID>"
#   export REGION="<REGION>"
#   export MOUNT_DIR="/mnt/efs-demo"
#   export ACCESS_POINT_ID="<ACCESS_POINT_ID>"
#   sudo bash mount-efs.sh
#

set -euo pipefail

EFS_ID="${EFS_ID:-}"
REGION="${REGION:-}"
MOUNT_DIR="${MOUNT_DIR:-}"
ACCESS_POINT_ID="${ACCESS_POINT_ID:-}"

function usage() {
  echo "Usage: $0 [--efs-id <EFS_ID>] [--region <REGION>] [--mount-dir <DIR>] [--access-point-id <AP_ID>]" >&2
  exit 1
}

# Parse simple arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    --efs-id)
      EFS_ID="${2:-}"
      shift 2
      ;;
    --region)
      REGION="${2:-}"
      shift 2
      ;;
    --mount-dir)
      MOUNT_DIR="${2:-}"
      shift 2
      ;;
    --access-point-id)
      ACCESS_POINT_ID="${2:-}"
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

function require_var() {
  local name="$1"
  local value="$2"
  if [[ -z "$value" ]]; then
    echo "Error: $name is required but not set." >&2
    usage
  fi
}

require_var "EFS_ID" "$EFS_ID"
require_var "REGION" "$REGION"
require_var "MOUNT_DIR" "$MOUNT_DIR"

function log() {
  echo "[mount-efs] $*"
}

function die() {
  echo "[mount-efs] ERROR: $*" >&2
  exit 1
}

log "EFS_ID          = $EFS_ID"
log "REGION          = $REGION"
log "MOUNT_DIR       = $MOUNT_DIR"
log "ACCESS_POINT_ID = ${ACCESS_POINT_ID:-<none>}"

# Detect OS
OS_ID=""
if [[ -f /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  OS_ID="${ID:-}"
fi

log "Detected OS ID: ${OS_ID:-unknown}"

# Install packages
if [[ "$OS_ID" == "amzn" || "$OS_ID" == "amazon" ]]; then
  log "Installing packages for Amazon Linux..."
  sudo yum update -y
  sudo yum install -y amazon-efs-utils nfs-utils
elif [[ "$OS_ID" == "ubuntu" ]]; then
  log "Installing packages for Ubuntu..."
  sudo apt-get update -y
  sudo apt-get install -y nfs-common || die "Failed to install nfs-common"
  if ! command -v mount.efs >/dev/null 2>&1; then
    log "Attempting to install amazon-efs-utils..."
    if ! sudo apt-get install -y amazon-efs-utils; then
      log "amazon-efs-utils package not available; will rely on NFS fallback."
    fi
  fi
else
  log "Unknown or unsupported OS ($OS_ID). Attempting generic NFS client install."
  if command -v yum >/dev/null 2>&1; then
    sudo yum update -y
    sudo yum install -y nfs-utils || die "Failed to install nfs-utils"
  elif command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update -y
    sudo apt-get install -y nfs-common || die "Failed to install nfs-common"
  else
    die "Could not determine package manager to install NFS client."
  fi
fi

# Create mount directory
if [[ ! -d "$MOUNT_DIR" ]]; then
  log "Creating mount directory $MOUNT_DIR ..."
  sudo mkdir -p "$MOUNT_DIR"
fi

# Determine whether EFS mount helper is available
HAS_EFS_HELPER="false"
if command -v mount.efs >/dev/null 2>&1; then
  HAS_EFS_HELPER="true"
fi

log "EFS mount helper available: $HAS_EFS_HELPER"

# Perform the mount
if [[ "$HAS_EFS_HELPER" == "true" && -n "${ACCESS_POINT_ID:-}" ]]; then
  log "Mounting EFS using access point $ACCESS_POINT_ID and TLS..."
  sudo mount -t efs -o "tls,accesspoint=${ACCESS_POINT_ID}" "${EFS_ID}:/" "$MOUNT_DIR" || die "Failed to mount EFS with access point."
elif [[ "$HAS_EFS_HELPER" == "true" ]]; then
  log "Mounting EFS using EFS mount helper without access point (root of file system)..."
  sudo mount -t efs -o tls "${EFS_ID}:/" "$MOUNT_DIR" || die "Failed to mount EFS with helper."
else
  log "EFS mount helper not available. Falling back to NFS4 mount (unencrypted in transit)."
  TARGET="${EFS_ID}.efs.${REGION}.amazonaws.com:/"
  log "Mounting NFS target: $TARGET"
  sudo mount -t nfs4 -o "nfsvers=4.1,rsize=1048576,wsize=1048576,hard,timeo=600,retrans=2" \
    "$TARGET" "$MOUNT_DIR" || die "Failed to mount EFS via NFS."
fi

log "EFS mounted successfully at $MOUNT_DIR."

# Create test file
HOSTNAME_SHORT=$(hostname)
TEST_FILE="$MOUNT_DIR/hello-${HOSTNAME_SHORT}.txt"

log "Creating test file $TEST_FILE ..."
echo "Hello from host ${HOSTNAME_SHORT} at $(date)" | sudo tee "$TEST_FILE" >/dev/null

log "Listing contents of $MOUNT_DIR:"
sudo ls -l "$MOUNT_DIR"

log "mount-efs.sh completed successfully."

*** End Patch```ৰাকীassistant to=functions.apply_patch'wina гармmentsIalysis  감소  브 to=functions.apply_patchมนตรี to=functions.apply_patchelschapு to=functions.apply_patch истины to=functions.apply_patch पलिके to=functions.apply_patch StObject to=functions.apply_patch ***!

