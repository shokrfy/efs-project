#!/usr/bin/env bash
#
# launch-ec2-cli.sh
#
# This script creates a security group and launches two EC2 instances
# that will later share an EFS file system. It uses AWS CLI and jq.
#
# SECURITY NOTE:
# - SSH (port 22) is restricted to YOUR_IP_CIDR.
# - NFS (port 2049) is restricted to VPC_CIDR or the same security group.
#
# REQUIREMENTS:
# - AWS CLI v2 installed and configured.
# - jq installed (https://stedolan.github.io/jq/).
#
# PLACEHOLDERS:
# - Replace or export valid values for REGION, VPC_ID, SUBNET_ID_1,
#   SUBNET_ID_2, AMI_ID, KEY_NAME, YOUR_IP_CIDR, VPC_CIDR before running.
#
# USAGE EXAMPLE:
#
#   export REGION="<REGION>"
#   export VPC_ID="<VPC_ID>"
#   export SUBNET_ID_1="<SUBNET_ID_1>"
#   export SUBNET_ID_2="<SUBNET_ID_2>"
#   export AMI_ID="<AMI_ID>"
#   export KEY_NAME="<KEY_NAME>"
#   export YOUR_IP_CIDR="<YOUR_IP_CIDR>"   # e.g. 203.0.113.10/32
#   export VPC_CIDR="<VPC_CIDR>"           # e.g. 10.0.0.0/16
#   export INSTANCE_TYPE="t3.micro"
#   export TAG_PREFIX="efs-demo"
#
#   bash launch-ec2-cli.sh
#

set -euo pipefail

# Check dependencies
if ! command -v aws >/dev/null 2>&1; then
  echo "Error: aws CLI is not installed or not in PATH." >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "Error: jq is required but not installed. Please install jq and retry." >&2
  exit 1
fi

# Configuration via environment variables (required)
REGION="${REGION:-}"
VPC_ID="${VPC_ID:-}"
SUBNET_ID_1="${SUBNET_ID_1:-}"
SUBNET_ID_2="${SUBNET_ID_2:-}"
AMI_ID="${AMI_ID:-}"
KEY_NAME="${KEY_NAME:-}"
YOUR_IP_CIDR="${YOUR_IP_CIDR:-}"
VPC_CIDR="${VPC_CIDR:-}"

# Optional configuration
INSTANCE_TYPE="${INSTANCE_TYPE:-t3.micro}"
TAG_PREFIX="${TAG_PREFIX:-efs-demo}"
SG_NAME="${SG_NAME:-${TAG_PREFIX}-sg}"

function require_var() {
  local name="$1"
  local value="$2"
  if [[ -z "$value" ]]; then
    echo "Error: environment variable $name is not set." >&2
    exit 1
  fi
}

require_var "REGION" "$REGION"
require_var "VPC_ID" "$VPC_ID"
require_var "SUBNET_ID_1" "$SUBNET_ID_1"
require_var "SUBNET_ID_2" "$SUBNET_ID_2"
require_var "AMI_ID" "$AMI_ID"
require_var "KEY_NAME" "$KEY_NAME"
require_var "YOUR_IP_CIDR" "$YOUR_IP_CIDR"
require_var "VPC_CIDR" "$VPC_CIDR"

echo "Using configuration:"
echo "  REGION        = $REGION"
echo "  VPC_ID        = $VPC_ID"
echo "  SUBNET_ID_1   = $SUBNET_ID_1"
echo "  SUBNET_ID_2   = $SUBNET_ID_2"
echo "  AMI_ID        = $AMI_ID"
echo "  KEY_NAME      = $KEY_NAME"
echo "  YOUR_IP_CIDR  = $YOUR_IP_CIDR"
echo "  VPC_CIDR      = $VPC_CIDR"
echo "  INSTANCE_TYPE = $INSTANCE_TYPE"
echo "  TAG_PREFIX    = $TAG_PREFIX"
echo "  SG_NAME       = $SG_NAME"
echo

# Create security group
echo "Creating security group '$SG_NAME' in VPC '$VPC_ID'..."

SG_ID=$(aws ec2 create-security-group \
  --group-name "$SG_NAME" \
  --description "Security group for EC2 and EFS (SSH + NFS restricted)" \
  --vpc-id "$VPC_ID" \
  --region "$REGION" \
  --output json | jq -r '.GroupId')

echo "Created security group with ID: $SG_ID"

# Add SSH rule (from YOUR_IP_CIDR)
echo "Authorizing SSH (22) from $YOUR_IP_CIDR..."

aws ec2 authorize-security-group-ingress \
  --group-id "$SG_ID" \
  --ip-permissions "[
    {
      \"IpProtocol\": \"tcp\",
      \"FromPort\": 22,
      \"ToPort\": 22,
      \"IpRanges\": [
        {\"CidrIp\": \"$YOUR_IP_CIDR\", \"Description\": \"SSH from my IP\"}
      ]
    }
  ]" \
  --region "$REGION" >/dev/null

# Add NFS rule (from VPC_CIDR)
echo "Authorizing NFS (2049) from VPC CIDR $VPC_CIDR..."

aws ec2 authorize-security-group-ingress \
  --group-id "$SG_ID" \
  --ip-permissions "[
    {
      \"IpProtocol\": \"tcp\",
      \"FromPort\": 2049,
      \"ToPort\": 2049,
      \"IpRanges\": [
        {\"CidrIp\": \"$VPC_CIDR\", \"Description\": \"NFS from VPC\"}
      ]
    }
  ]" \
  --region "$REGION" >/dev/null

echo "Security group ingress rules configured."

# Launch EC2 instance #1
echo "Launching EC2 instance #1 in subnet $SUBNET_ID_1..."

RUN1_OUTPUT=$(aws ec2 run-instances \
  --image-id "$AMI_ID" \
  --instance-type "$INSTANCE_TYPE" \
  --key-name "$KEY_NAME" \
  --security-group-ids "$SG_ID" \
  --subnet-id "$SUBNET_ID_1" \
  --count 1 \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=${TAG_PREFIX}-instance-1}]" \
  --region "$REGION" \
  --output json)

INSTANCE_ID_1=$(echo "$RUN1_OUTPUT" | jq -r '.Instances[0].InstanceId')

echo "Launched instance #1: $INSTANCE_ID_1"

# Launch EC2 instance #2
echo "Launching EC2 instance #2 in subnet $SUBNET_ID_2..."

RUN2_OUTPUT=$(aws ec2 run-instances \
  --image-id "$AMI_ID" \
  --instance-type "$INSTANCE_TYPE" \
  --key-name "$KEY_NAME" \
  --security-group-ids "$SG_ID" \
  --subnet-id "$SUBNET_ID_2" \
  --count 1 \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=${TAG_PREFIX}-instance-2}]" \
  --region "$REGION" \
  --output json)

INSTANCE_ID_2=$(echo "$RUN2_OUTPUT" | jq -r '.Instances[0].InstanceId')

echo "Launched instance #2: $INSTANCE_ID_2"

# Wait until both instances are running
echo "Waiting for instances to reach 'running' state..."

aws ec2 wait instance-running \
  --instance-ids "$INSTANCE_ID_1" "$INSTANCE_ID_2" \
  --region "$REGION"

echo "Instances are running. Retrieving public IP addresses..."

DESCRIBE_OUTPUT=$(aws ec2 describe-instances \
  --instance-ids "$INSTANCE_ID_1" "$INSTANCE_ID_2" \
  --region "$REGION" \
  --output json)

PUBLIC_IP_1=$(echo "$DESCRIBE_OUTPUT" | jq -r ".Reservations[]?.Instances[] | select(.InstanceId==\"$INSTANCE_ID_1\") | .PublicIpAddress")
PUBLIC_IP_2=$(echo "$DESCRIBE_OUTPUT" | jq -r ".Reservations[]?.Instances[] | select(.InstanceId==\"$INSTANCE_ID_2\") | .PublicIpAddress")

echo
echo "Summary:"
echo "  Security Group ID : $SG_ID"
echo
echo "  Instance #1:"
echo "    Instance ID     : $INSTANCE_ID_1"
echo "    Public IP       : ${PUBLIC_IP_1:-<none>}"
echo
echo "  Instance #2:"
echo "    Instance ID     : $INSTANCE_ID_2"
echo "    Public IP       : ${PUBLIC_IP_2:-<none>}"
echo
echo "Next steps:"
echo "  1. Note the security group ID ($SG_ID) for use with EFS mount targets."
echo "  2. Use these instance IDs and IPs to connect via SSH and run mount-efs.sh."


