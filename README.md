## efs-shared-ec2: Shared Amazon EFS Storage Between Two EC2 Instances

This repository shows, step-by-step, how to create two Amazon EC2 instances and share storage between them using Amazon Elastic File System (EFS).  
All instructions and examples use placeholders (such as `<REGION>`, `<VPC_ID>`) so you can safely adapt them to your own AWS account and region.

> **Important security note:** This guide follows security best practices. **Do not expose NFS (port 2049) to the public internet.** Restrict SSH to your own IP, and keep EFS accessible only from trusted networks or security groups.

---

### Table of Contents

1. [Overview](#overview)
2. [Architecture Summary](#architecture-summary)
3. [Prerequisites](#prerequisites)
4. [Repository Structure](#repository-structure)
5. [Step-by-Step Guide](#step-by-step-guide)
   1. [Step 1: Verify or Create VPC and Subnets](#step-1-verify-or-create-vpc-and-subnets)
   2. [Step 2: Create Security Group for EC2 and EFS](#step-2-create-security-group-for-ec2-and-efs)
   3. [Step 3: Launch EC2 Instance #1](#step-3-launch-ec2-instance-1)
   4. [Step 4: Launch EC2 Instance #2](#step-4-launch-ec2-instance-2)
   5. [Step 5: Create EFS File System and Access Point](#step-5-create-efs-file-system-and-access-point)
   6. [Step 6: Create EFS Mount Targets](#step-6-create-efs-mount-targets)
   7. [Step 7: Install EFS Utilities and Mount on Each Instance](#step-7-install-efs-utilities-and-mount-on-each-instance)
   8. [Step 8: Test the Shared Storage](#step-8-test-the-shared-storage)
   9. [Step 9: Cleanup Resources](#step-9-cleanup-resources)
6. [Using the Helper Scripts](#using-the-helper-scripts)
   1. [`launch-ec2-cli.sh`](#launch-ec2-clish)
   2. [`mount-efs.sh`](#mount-efssh)
   3. [`verify-share.sh`](#verify-sharesh)
7. [CloudFormation Template Usage](#cloudformation-template-usage)
8. [Security and IAM Best Practices](#security-and-iam-best-practices)
9. [Troubleshooting](#troubleshooting)
10. [Checklist](#checklist)
11. [Uploading This Repository to GitHub](#uploading-this-repository-to-github)
12. [Screenshot Placeholders in `docs/`](#screenshot-placeholders-in-docs)
13. [License](#license)
14. [Contributing](#contributing)

---

## Overview

This project demonstrates how to:

- Launch two EC2 instances in the same VPC and Availability Zone(s).
- Create an Amazon EFS file system with an Access Point.
- Mount the EFS file system from both instances (using either the EFS mount helper or NFS).
- Verify that files created on one instance are visible on the other instance.
- Clean up all resources when you are done.

The instructions include both **AWS Management Console** and **AWS CLI** approaches.  
All account- or region-specific values are written as placeholders that you must replace:

- `<REGION>`: The AWS Region (for example, `us-east-1`).
- `<VPC_ID>`: Your VPC ID (for example, `vpc-0123456789abcdef0`).
- `<SUBNET_ID_1>`, `<SUBNET_ID_2>`: Subnet IDs in the same VPC.
- `<AMI_ID>`: An appropriate Amazon Machine Image ID.
- `<KEY_NAME>`: The name of an existing EC2 key pair.
- `<YOUR_IP>` or `<YOUR_IP_CIDR>`: Your public IP address in CIDR format, for example `203.0.113.10/32`.
- `<VPC_CIDR>`: Your VPC CIDR block, for example `10.0.0.0/16`.
- `<EFS_ID>`: The ID of your EFS file system.
- `<ACCESS_POINT_ID>`: The ID of your EFS access point.

---

## Architecture Summary

The final architecture includes:

- **1 VPC** with at least **2 subnets**.
- **1 Security Group** allowing:
  - SSH (TCP 22) **only from your IP**.
  - NFS (TCP 2049) only from:
    - the VPC CIDR, or
    - the same security group (recommended).
- **2 EC2 instances** (Instance #1 and Instance #2).
- **1 EFS file system**:
  - Encrypted at rest.
  - With mount targets in selected subnets.
  - With a POSIX-configured **Access Point**.
- Both EC2 instances mount the same EFS file system and share files.

---

## Prerequisites

1. **AWS Account**
   - An active AWS account with permissions to create VPCs, subnets, security groups, EC2 instances, and EFS resources.
   - The user or role you use should have at least:
     - `ec2:*` (or narrower actions like `Describe*`, `RunInstances`, `CreateSecurityGroup`, `AuthorizeSecurityGroupIngress`, etc.).
     - `elasticfilesystem:*` (or the specific EFS actions used).
     - `cloudformation:*` if you plan to use the CloudFormation template.

2. **AWS CLI**
   - Install the AWS CLI v2.
   - Configure it with an IAM user or role:
     ```bash
     aws configure
     ```
   - Make sure the default region is set or use `--region <REGION>` on each command.

3. **`jq` Command-Line JSON Processor**
   - Required for the helper scripts, especially `launch-ec2-cli.sh`.
   - Install `jq` on your local machine:
     - On macOS: `brew install jq`
     - On Linux (Debian/Ubuntu): `sudo apt-get install -y jq`
     - On Windows (using package managers or manual download).

4. **SSH Key Pair**
   - Create or reuse an EC2 key pair in `<REGION>`.
   - Key pair name: `<KEY_NAME>`.
   - Store the private key securely and restrict its permissions:
     ```bash
     chmod 600 /path/to/<KEY_NAME>.pem
     ```

5. **Region and AZ Notes**
   - Ensure that your **EC2 instances and EFS file system are in the same region** (`<REGION>`).
   - For optimal performance and lower latency, create EFS mount targets in the same **Availability Zones** as your instances.

---

## Repository Structure

```text
efs-shared-ec2/
├─ README.md
├─ .gitignore
├─ LICENSE
├─ CONTRIBUTING.md
├─ docs/
│  ├─ 01-console-login.png
│  ├─ 02-ec2-launch-1-config.png
│  ├─ 03-ec2-launch-2-config.png
│  ├─ 04-security-groups.png
│  ├─ 05-create-efs.png
│  ├─ 06-efs-access-point.png
│  ├─ 07-mount-commands-instance1.png
│  ├─ 08-mount-commands-instance2.png
│  ├─ 09-verify-share.png
├─ scripts/
│  ├─ launch-ec2-cli.sh
│  ├─ mount-efs.sh
│  └─ verify-share.sh
└─ infrastructure/
   └─ cloudformation.yml
```

---

## Step-by-Step Guide

### Step 1: Verify or Create VPC and Subnets

**Goal:** Ensure you have a VPC and at least two subnets (ideally in different Availability Zones) where you will place your EC2 instances and EFS mount targets.

#### 1.1 Why This Matters

- EFS is a **regional** service but uses **mount targets** that are associated with subnets.
- EC2 instances must be in the **same VPC** as the EFS mount targets to access EFS via NFS.
- Placing instances and mount targets in the same Availability Zones reduces latency and data transfer costs.

#### 1.2 Console: Verify VPC and Subnets

1. Sign in to the AWS Management Console.
2. Navigate to: **AWS Console → VPC → Your VPCs**.
3. Confirm that a VPC exists that you want to use, for example with CIDR `<VPC_CIDR>`.
4. Navigate to: **AWS Console → VPC → Subnets**.
5. Confirm you have at least:
   - `Subnet #1`: `<SUBNET_ID_1>` in `Availability Zone A`.
   - `Subnet #2`: `<SUBNET_ID_2>` in `Availability Zone B` (optional but recommended).

If you do not have these, follow the VPC wizard to create a new VPC and subnets.

#### 1.3 CLI: Describe Existing VPCs and Subnets

```bash
aws ec2 describe-vpcs --region <REGION>

aws ec2 describe-subnets \
  --filters "Name=vpc-id,Values=<VPC_ID>" \
  --region <REGION>
```

Review the output and identify the VPC and subnet IDs you want to use.

---

### Step 2: Create Security Group for EC2 and EFS

**Goal:** Create a security group that:

- Allows **SSH (22)** from **your IP only**.
- Allows **NFS (2049)** **only from trusted sources**:
  - Either from your **VPC CIDR** (`<VPC_CIDR>`), **or**
  - From the **same security group** (recommended).

> **Security best practice:** **Never** allow NFS (2049) from `0.0.0.0/0`. EFS should be accessible only from your private network or approved security groups.

#### 2.1 Console: Create Security Group

1. Navigate to: **AWS Console → EC2 → Security Groups**.
2. Click **Create security group**.
3. Set:
   - **Security group name:** `efs-ec2-sg` (or similar).
   - **Description:** `Security group for EC2 + EFS (SSH + NFS restricted)`.
   - **VPC:** `<VPC_ID>`.
4. Under **Inbound rules**, add:
   - Rule 1:
     - **Type:** SSH
     - **Protocol:** TCP
     - **Port range:** 22
     - **Source:** `My IP` (or manually set `<YOUR_IP_CIDR>`)
   - Rule 2 (option A – CIDR-based):
     - **Type:** NFS
     - **Protocol:** TCP
     - **Port range:** 2049
     - **Source:** `<VPC_CIDR>`
5. (Optional but recommended) After the SG is created, you can edit it so that NFS is restricted from the **same security group** instead of the VPC CIDR.
6. Save the security group and note its ID: `<SG_ID>`.

#### 2.2 CLI: Create Security Group and Rules

```bash
aws ec2 create-security-group \
  --group-name efs-ec2-sg \
  --description "Security group for EC2 and EFS (SSH + NFS restricted)" \
  --vpc-id <VPC_ID> \
  --region <REGION>
```

Note the returned `GroupId` as `<SG_ID>`.

```bash
# Allow SSH from your IP only
aws ec2 authorize-security-group-ingress \
  --group-id <SG_ID> \
  --ip-permissions '[
    {
      "IpProtocol": "tcp",
      "FromPort": 22,
      "ToPort": 22,
      "IpRanges": [{"CidrIp": "<YOUR_IP_CIDR>", "Description": "SSH from my IP"}]
    }
  ]' \
  --region <REGION>

# Allow NFS from within the VPC CIDR only (option A)
aws ec2 authorize-security-group-ingress \
  --group-id <SG_ID> \
  --ip-permissions '[
    {
      "IpProtocol": "tcp",
      "FromPort": 2049,
      "ToPort": 2049,
      "IpRanges": [{"CidrIp": "<VPC_CIDR>", "Description": "NFS from VPC"}]
    }
  ]' \
  --region <REGION>
```

Alternatively, to restrict NFS only from the **same security group** (option B):

```bash
aws ec2 authorize-security-group-ingress \
  --group-id <SG_ID> \
  --ip-permissions '[
    {
      "IpProtocol": "tcp",
      "FromPort": 2049,
      "ToPort": 2049,
      "UserIdGroupPairs": [{"GroupId": "<SG_ID>", "Description": "NFS from same SG"}]
    }
  ]' \
  --region <REGION>
```

---

### Step 3: Launch EC2 Instance #1

**Goal:** Launch the first EC2 instance that will mount EFS.

#### 3.1 Console: Launch Instance #1

1. Navigate to: **AWS Console → EC2 → Instances → Launch instances**.
2. **Name and tags:**
   - Name: `efs-demo-instance-1`.
3. **Application and OS Images (AMI):**
   - Choose an Amazon Linux 2 or Ubuntu AMI compatible with your region.
   - Example placeholder: `<AMI_ID>`.
4. **Instance type:**
   - Example: `t3.micro` or `t2.micro` for testing.
5. **Key pair (login):**
   - Select `<KEY_NAME>`.
6. **Network settings:**
   - VPC: `<VPC_ID>`.
   - Subnet: `<SUBNET_ID_1>`.
   - Auto-assign public IP: Enabled (for SSH from the internet).
   - Firewall (security groups): Select **existing security group** and pick `<SG_ID>`.
7. **Storage:**
   - Use default EBS settings or adjust as needed.
8. **Advanced details (optional):**
   - Do not add user data for now. You will run mount commands manually or with the scripts.
9. Click **Launch instance** and wait until the instance state is **running**.

Make sure to capture a screenshot similar to `docs/02-ec2-launch-1-config.png` if you are documenting the process visually.

#### 3.2 CLI: Launch Instance #1

```bash
aws ec2 run-instances \
  --image-id <AMI_ID> \
  --instance-type t3.micro \
  --key-name <KEY_NAME> \
  --security-group-ids <SG_ID> \
  --subnet-id <SUBNET_ID_1> \
  --count 1 \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=efs-demo-instance-1}]' \
  --region <REGION>
```

Record the `InstanceId` as `<INSTANCE_ID_1>`.

---

### Step 4: Launch EC2 Instance #2

**Goal:** Launch a second EC2 instance that will share the same EFS file system.

#### 4.1 Console: Launch Instance #2

Repeat the process from Step 3, with the following differences:

1. **Name and tags:**
   - Name: `efs-demo-instance-2`.
2. **Subnet:**
   - Use `<SUBNET_ID_2>` (ideally in a different Availability Zone), or reuse `<SUBNET_ID_1>` if needed.
3. **Security group:**
   - Reuse `<SG_ID>`.

Launch the instance and wait for the state to be **running**.

#### 4.2 CLI: Launch Instance #2

```bash
aws ec2 run-instances \
  --image-id <AMI_ID> \
  --instance-type t3.micro \
  --key-name <KEY_NAME> \
  --security-group-ids <SG_ID> \
  --subnet-id <SUBNET_ID_2> \
  --count 1 \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=efs-demo-instance-2}]' \
  --region <REGION>
```

Record the `InstanceId` as `<INSTANCE_ID_2>`.

---

### Step 5: Create EFS File System and Access Point

**Goal:** Create an EFS file system and an Access Point with POSIX settings so both EC2 instances can share files easily and securely.

#### 5.1 Console: Create EFS File System

1. Navigate to: **AWS Console → EFS → File systems → Create file system**.
2. **File system settings:**
   - Name: `efs-demo-filesystem`.
   - VPC: `<VPC_ID>`.
3. **Network access:**
   - Ensure mount targets are created in the appropriate subnets (you can adjust later in Step 6).
   - Associate the security group `<SG_ID>` with each mount target.
4. **File system policy and encryption:**
   - Enable encryption (default for new EFS file systems).
5. Review and click **Create**.

Record the EFS file system ID as `<EFS_ID>`.

#### 5.2 Console: Create Access Point

1. In the EFS console, select your new file system `<EFS_ID>`.
2. Go to the **Access points** tab.
3. Click **Create access point**.
4. Configure:
   - Name: `efs-demo-access-point`.
   - Root directory path: `/shared`.
   - POSIX user:
     - User ID (UID): `1000`
     - Group ID (GID): `1000`
   - Root directory creation permissions:
     - Owner UID: `1000`
     - Owner GID: `1000`
     - Permissions: `0755`
5. Click **Create access point**.

Record the Access Point ID as `<ACCESS_POINT_ID>`.

#### 5.3 CLI: Create File System and Access Point

```bash
# Create the EFS file system
aws efs create-file-system \
  --creation-token "efs-demo-token" \
  --performance-mode generalPurpose \
  --encrypted \
  --region <REGION>
```

Record the returned `FileSystemId` as `<EFS_ID>`.

```bash
# Create an access point with POSIX settings
aws efs create-access-point \
  --file-system-id <EFS_ID> \
  --posix-user Uid=1000,Gid=1000 \
  --root-directory 'Path=/shared,CreationInfo={OwnerUid=1000,OwnerGid=1000,Permissions=0755}' \
  --tags Key=Name,Value=efs-demo-access-point \
  --region <REGION>
```

Record the `AccessPointId` as `<ACCESS_POINT_ID>`.

---

### Step 6: Create EFS Mount Targets

**Goal:** Ensure EFS has mount targets in each subnet where your EC2 instances run.

#### 6.1 Console: Configure Mount Targets

1. Navigate to: **AWS Console → EFS → File systems → `<EFS_ID>` → Network**.
2. Check the Availability Zones and subnets listed.
3. For each subnet where you have an instance (`<SUBNET_ID_1>`, `<SUBNET_ID_2>`):
   - Create or verify a mount target exists in that subnet.
   - Assign the security group `<SG_ID>` to each mount target.

#### 6.2 CLI: Note on Mount Targets

This repository does not provide a full CLI example for creating mount targets because it is often easier and less error-prone to configure them in the console. However, you can refer to the AWS CLI documentation for `aws efs create-mount-target` if you prefer to use the CLI.

---

### Step 7: Install EFS Utilities and Mount on Each Instance

**Goal:** Install the required software and mount the EFS file system (via Access Point or directly) on both instances.

You can either follow the manual commands below, or use the helper script `scripts/mount-efs.sh`.

#### 7.1 Connect to Each Instance

From your local machine:

```bash
ssh -i /path/to/<KEY_NAME>.pem ec2-user@<INSTANCE_1_PUBLIC_IP>
# or for Ubuntu:
ssh -i /path/to/<KEY_NAME>.pem ubuntu@<INSTANCE_1_PUBLIC_IP>
```

Repeat for Instance #2 using `<INSTANCE_2_PUBLIC_IP>`.

#### 7.2 Install Packages (Amazon Linux 2)

On **Amazon Linux 2**:

```bash
sudo yum update -y
sudo yum install -y amazon-efs-utils nfs-utils
```

#### 7.3 Install Packages (Ubuntu)

On **Ubuntu**:

```bash
sudo apt-get update -y
sudo apt-get install -y nfs-common
# Try to install amazon-efs-utils if available in your distribution
sudo apt-get install -y amazon-efs-utils || echo "amazon-efs-utils not available; will use NFS fallback."
```

#### 7.4 Create Mount Directory

On each instance:

```bash
sudo mkdir -p /mnt/efs-demo
```

#### 7.5 Mount Using Access Point (Recommended)

If `amazon-efs-utils` and the EFS mount helper are available (`/sbin/mount.efs`), run:

```bash
sudo mount -t efs -o tls,accesspoint=<ACCESS_POINT_ID> <EFS_ID>:/ /mnt/efs-demo
```

This uses the Access Point, automatically applying the POSIX user and directory settings.

#### 7.6 Mount Using Plain NFS (Fallback)

If the EFS mount helper is not available:

```bash
sudo mount -t nfs4 -o nfsvers=4.1,rsize=1048576,wsize=1048576,hard,timeo=600,retrans=2 \
  <EFS_ID>.efs.<REGION>.amazonaws.com:/ /mnt/efs-demo
```

> **Security note:** If you use NFS without TLS, NFS traffic is not encrypted in transit. In production, prefer the EFS mount helper with TLS where available.

---

### Step 8: Test the Shared Storage

**Goal:** Confirm that files created on one instance are visible on the other instance.

#### 8.1 On Instance #1

```bash
cd /mnt/efs-demo
echo "Hello from instance 1 at $(date)" | sudo tee hello-instance1.txt
sudo ls -l
```

You should see `hello-instance1.txt` in the directory.

#### 8.2 On Instance #2

```bash
cd /mnt/efs-demo
sudo ls -l
sudo cat hello-instance1.txt
```

You should see the same file and its contents.  
Now create a file from instance 2:

```bash
echo "Hello from instance 2 at $(date)" | sudo tee hello-instance2.txt
sudo ls -l
```

Back on Instance #1:

```bash
cd /mnt/efs-demo
sudo ls -l
sudo cat hello-instance2.txt
```

If both instances can see and read each other’s files, the shared EFS setup is working.

---

### Step 9: Cleanup Resources

**Goal:** Avoid ongoing charges by deleting resources when you no longer need them.

> **Warning:** Cleanup is destructive. Make sure you have backed up any data you need.

#### 9.1 Terminate EC2 Instances

Console:

1. **AWS Console → EC2 → Instances**.
2. Select `efs-demo-instance-1` and `efs-demo-instance-2`.
3. Choose **Instance state → Terminate instance**.

CLI:

```bash
aws ec2 terminate-instances \
  --instance-ids <INSTANCE_ID_1> <INSTANCE_ID_2> \
  --region <REGION>
```

#### 9.2 Delete EFS Access Point

Console:

1. **AWS Console → EFS → File systems → `<EFS_ID>` → Access points**.
2. Select `efs-demo-access-point` (`<ACCESS_POINT_ID>`).
3. Choose **Delete**.

CLI:

```bash
aws efs delete-access-point \
  --access-point-id <ACCESS_POINT_ID> \
  --region <REGION>
```

#### 9.3 Delete EFS File System

Make sure it is no longer mounted anywhere.

Console:

1. **AWS Console → EFS → File systems**.
2. Select `<EFS_ID>`.
3. Choose **Delete** and confirm.

CLI:

```bash
aws efs delete-file-system \
  --file-system-id <EFS_ID> \
  --region <REGION>
```

#### 9.4 Delete Security Group

Console:

1. **AWS Console → EC2 → Security Groups**.
2. Select `<SG_ID>` (ensure it is not attached to any instance or mount target).
3. Choose **Delete security group**.

CLI:

```bash
aws ec2 delete-security-group \
  --group-id <SG_ID> \
  --region <REGION>
```

#### 9.5 Optional: Delete VPC and Subnets

If created only for this demo and not used elsewhere, you can remove them via the VPC console or CLI.

---

## Using the Helper Scripts

All scripts are located in the `scripts/` directory.

> **Important:** The scripts use placeholders (`<REGION>`, `<VPC_ID>`, etc.).  
> You **must** export valid values or modify the scripts before running them.  
> **Do not** run the scripts unchanged in a real AWS account.

### `launch-ec2-cli.sh`

**Purpose:** Create a security group and launch two EC2 instances using the AWS CLI, then print their IDs and public IPs.

**Requirements:**

- AWS CLI configured.
- `jq` installed.
- Environment variables set:

  - `REGION`
  - `VPC_ID`
  - `SUBNET_ID_1`
  - `SUBNET_ID_2`
  - `AMI_ID`
  - `KEY_NAME`
  - `YOUR_IP_CIDR` (for example `203.0.113.10/32`)
  - `VPC_CIDR` (for example `10.0.0.0/16`)
  - Optional: `INSTANCE_TYPE`, `TAG_PREFIX`

**Example usage:**

```bash
cd scripts

export REGION="<REGION>"
export VPC_ID="<VPC_ID>"
export SUBNET_ID_1="<SUBNET_ID_1>"
export SUBNET_ID_2="<SUBNET_ID_2>"
export AMI_ID="<AMI_ID>"
export KEY_NAME="<KEY_NAME>"
export YOUR_IP_CIDR="<YOUR_IP_CIDR>"
export VPC_CIDR="<VPC_CIDR>"
export INSTANCE_TYPE="t3.micro"
export TAG_PREFIX="efs-demo"

bash launch-ec2-cli.sh
```

The script will:

1. Create a security group.
2. Add SSH and NFS rules (following best practices).
3. Launch two instances.
4. Wait until they are running.
5. Print their instance IDs and public IP addresses.

---

### `mount-efs.sh`

**Purpose:** Intended to run **on each EC2 instance**.  
It:

- Detects whether the instance is running Amazon Linux or Ubuntu.
- Installs required packages (`amazon-efs-utils` or `nfs-common`).
- Creates a mount directory.
- Mounts the EFS file system, using an Access Point if provided.
- Creates a test file and lists the contents.

**Parameters:**

- `EFS_ID` (required)
- `REGION` (required)
- `MOUNT_DIR` (required)
- `ACCESS_POINT_ID` (optional)

You can pass them as environment variables or command-line arguments.

**Example usage (Amazon Linux 2 or Ubuntu):**

```bash
# On the instance
cd /home/ec2-user/scripts   # or another directory where scripts are placed

sudo bash mount-efs.sh \
  --efs-id "<EFS_ID>" \
  --region "<REGION>" \
  --mount-dir "/mnt/efs-demo" \
  --access-point-id "<ACCESS_POINT_ID>"
```

Or using environment variables:

```bash
export EFS_ID="<EFS_ID>"
export REGION="<REGION>"
export MOUNT_DIR="/mnt/efs-demo"
export ACCESS_POINT_ID="<ACCESS_POINT_ID>"

sudo bash mount-efs.sh
```

After running, the directory should contain a file like `hello-<hostname>.txt`.

---

### `verify-share.sh`

**Purpose:** Verify that the mount directory is accessible and list its files, printing any `hello-*.txt` files to confirm shared access.

**Parameters:**

- `MOUNT_DIR` (required, for example `/mnt/efs-demo`).

**Example usage:**

```bash
# On either instance
sudo bash verify-share.sh --mount-dir "/mnt/efs-demo"
```

The script will:

1. Check if the mount directory exists.
2. Confirm that it is a mount point.
3. List files in the directory.
4. Print contents of any `hello-*.txt` files.
5. Return a non-zero exit code if checks fail.

---

## CloudFormation Template Usage

The example template is at `infrastructure/cloudformation.yml`.

> **Important:** The template is an **example only** and is **not** ready for direct production use.  
> You must review and edit it before deployment.

The template demonstrates how to:

- Create a VPC and two subnets.
- Create an Internet Gateway and route table.
- Create a security group with SSH and NFS rules.
- Launch two EC2 instances (with AMI and key pair placeholders).
- Create an EFS file system with mount targets.
- Create an EFS access point.

### Placeholders to Edit

Before deploying:

1. Replace default CIDR blocks if needed.
2. Update or set:
   - AMI ID (parameter `InstanceAmiIdDefault` or related).
   - Key pair name (parameter `KeyName`).
   - Allowed SSH CIDR (parameter `SshCidr`).
   - Allowed NFS CIDR (parameter `NfsCidr`).

### Deploy Via AWS Console

1. Navigate to: **AWS Console → CloudFormation → Stacks → Create stack (with new resources)**.
2. Upload `infrastructure/cloudformation.yml`.
3. Specify stack name, such as `efs-shared-ec2-demo`.
4. Provide parameter values.
5. Review and create the stack.
6. Wait until stack status is **CREATE_COMPLETE**.

### Deploy Via AWS CLI

```bash
aws cloudformation deploy \
  --template-file infrastructure/cloudformation.yml \
  --stack-name efs-shared-ec2-demo \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides \
    KeyName="<KEY_NAME>" \
    InstanceAmiId="<AMI_ID>" \
    SshCidr="<YOUR_IP_CIDR>" \
    NfsCidr="<VPC_CIDR>" \
  --region <REGION>
```

Check the outputs of the stack for instance IDs, EFS file system ID, and access point ID.

---

## Security and IAM Best Practices

> **Key principle:** Always apply **least-privilege access** and **minimize the exposure** of your resources.

1. **Do not expose NFS to the internet**
   - Never create a security group rule for NFS (2049) with `0.0.0.0/0`.
   - Restrict NFS to:
     - Your VPC CIDR, and/or
     - Specific trusted security groups (for example, the same SG used by your EC2 instances).

2. **Restrict SSH access**
   - Limit SSH (22) to your IP address in CIDR form, for example `203.0.113.10/32`.
   - Avoid using `0.0.0.0/0` for SSH in production.
   - Use multi-factor authentication and strong key management.

3. **Use IAM with least privilege**
   - For a human operator:
     - Use an IAM user or role with a minimal set of permissions required to create and manage EC2, EFS, and VPC resources.
   - For automation (CI/CD or other systems):
     - Create dedicated IAM roles and policies.
     - Scope actions down to needed services and specific ARNs where possible (for example, specific file system or VPC).

4. **Encrypt data**
   - Enable EFS encryption at rest (default for new file systems).
   - Where supported, use EFS mount helper with TLS to encrypt data in transit.

5. **Audit and monitoring**
   - Enable AWS CloudTrail and VPC Flow Logs where appropriate.
   - Monitor security groups and resource changes regularly.

6. **Key and secret management**
   - Store private SSH keys securely.
   - Avoid committing any secrets or private keys into version control.
   - Use AWS Secrets Manager or Systems Manager Parameter Store for secrets where applicable.

---

## Troubleshooting

### Issue: Mount command hangs or times out

**Symptoms:** `mount` never completes, or returns a timeout error.

**Possible causes and fixes:**

1. **Security group rules**
   - Ensure the EFS mount targets and EC2 instances both reference the security group `<SG_ID>`.
   - Confirm that NFS (2049) inbound is allowed from your instances (via VPC CIDR or same SG).
   - Confirm outbound rules allow traffic (default SG outbound `0.0.0.0/0` is usually fine).

2. **Wrong VPC or subnet**
   - Verify that instances and EFS mount targets are in the same VPC.
   - Verify that each Availability Zone used by an instance has a mount target.

3. **Network path**
   - Check that subnets have route tables allowing traffic to the EFS service over the VPC networking.

### Issue: `Permission denied` when writing to EFS

**Symptoms:** You can mount EFS, but `touch` or `echo` to create files results in a permission error.

**Possible causes and fixes:**

1. **Incorrect POSIX ownership**
   - If you use an Access Point, ensure your user’s UID/GID matches the POSIX user defined on the Access Point.
   - Alternatively, use `sudo chown` and `chmod` as required on the mounted directory.

2. **Mounted root instead of Access Point path**
   - Verify that you mounted via Access Point using:
     ```bash
     mount -t efs -o tls,accesspoint=<ACCESS_POINT_ID> <EFS_ID>:/ /mnt/efs-demo
     ```
   - If you mounted directly (NFS), ensure directory permissions are correct.

### Issue: `amazon-efs-utils` not found

**Symptoms:** Installation of `amazon-efs-utils` fails.

**Fix:**

- Use the NFS fallback method for mounting:
  ```bash
  sudo mount -t nfs4 -o nfsvers=4.1 <EFS_ID>.efs.<REGION>.amazonaws.com:/ /mnt/efs-demo
  ```
- Optionally, install `amazon-efs-utils` from official sources or build from source as per AWS documentation.

### Issue: `verify-share.sh` exit code non-zero

**Symptoms:** Script reports failure or missing files.

**Fix:**

- Check that the mount directory exists and is mounted:
  ```bash
  mount | grep /mnt/efs-demo
  ```
- If required, rerun `mount-efs.sh`.
- Confirm that `hello-*.txt` files were created on at least one instance.

---

## Checklist

Use this checklist to track your progress.

- [ ] Confirm AWS account access and IAM permissions.
- [ ] Install and configure AWS CLI.
- [ ] Install `jq` locally (for helper scripts).
- [ ] Create or identify VPC (`<VPC_ID>`) and CIDR (`<VPC_CIDR>`).
- [ ] Create or identify subnets (`<SUBNET_ID_1>`, `<SUBNET_ID_2>`).
- [ ] Create Security Group (`<SG_ID>`) with:
  - [ ] SSH from `<YOUR_IP_CIDR>`.
  - [ ] NFS from `<VPC_CIDR>` or the same SG only.
- [ ] Launch EC2 instance #1 (`efs-demo-instance-1`).
- [ ] Launch EC2 instance #2 (`efs-demo-instance-2`).
- [ ] Create EFS file system (`<EFS_ID>`) with encryption enabled.
- [ ] Create EFS Access Point (`<ACCESS_POINT_ID>`).
- [ ] Configure EFS mount targets in all required subnets.
- [ ] Install EFS utilities / NFS packages on both instances.
- [ ] Mount EFS on both instances.
- [ ] Create and verify shared files (instance1 ↔ instance2).
- [ ] Run `verify-share.sh` on at least one instance.
- [ ] Perform cleanup (terminate instances, delete EFS, delete SG, optional VPC).

---

## Uploading This Repository to GitHub

Once you have created these files locally, you can push them to a new GitHub repository.

1. Initialize the repository:

   ```bash
   git init
   ```

2. Add all files:

   ```bash
   git add .
   ```

3. Commit your changes:

   ```bash
   git commit -m "Initial commit: EFS shared EC2 demo"
   ```

4. Create a new empty repository on GitHub (for example, `efs-shared-ec2`).

5. Add the remote origin:

   ```bash
   git remote add origin git@github.com:<YOUR_GITHUB_USERNAME>/efs-shared-ec2.git
   ```

6. Push to GitHub:

   ```bash
   git push -u origin main
   ```

Adjust the branch name (`main` or `master`) to match your preference or GitHub defaults.

---

## Screenshot Placeholders in `docs/`

You will find empty placeholder files in the `docs/` directory.  
Replace each file with an actual screenshot following these guidelines:

- File format: PNG.
- Recommended resolution: **1280×720** or **1920×1080**.
- Make sure all labels, code, and text are readable.

Refer to the **docs placeholder details** in the project documentation for the alt text, captions, breadcrumbs, and recommended resolution for each image.

---

## License

This project is licensed under the MIT License. See `LICENSE` for details.

---

## Contributing

Contributions are welcome. See `CONTRIBUTING.md` for guidelines on opening issues and submitting pull requests.


