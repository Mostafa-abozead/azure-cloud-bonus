# CloudVault on Azure — deployment configuration (CSE363 bonus)

This directory contains the complete, unapplied Terraform design for running the
existing CloudVault Docker application on Azure for the CSE363 Azure Cloud
Computing bonus. It reuses the CloudVault application and Dockerfile unchanged.

> **Nothing in this directory has been deployed.** Discovery was read-only. No
> `terraform plan`, `terraform apply`, provider registration, resource creation,
> or SAS token generation was performed. `terraform validate` was run offline.
> No subscription ID, credential, private key, SAS token, or secret is stored in
> these files. `terraform.tfvars` is intentionally absent from this repository.

## 1. Discovered Azure environment and design decisions

Read-only discovery on 2026-12-17 with Azure CLI `2.94.1` found:

| Item | Finding | Design consequence |
| --- | --- | --- |
| Subscription | `Azure for Students`, state `Enabled`, default | All resources go into one new resource group; cleanup is a single `terraform destroy` after removing CLI-created demo resources. |
| Signed-in identity | User with `Owner` at subscription scope | Enough to register providers, create resources, and create RBAC assignments. Owner is broader than least privilege; see blockers. |
| Resource providers | `Microsoft.Compute`, `Microsoft.Network`, `Microsoft.Storage` are `NotRegistered`; `Microsoft.Authorization` and `Microsoft.Resources` are `Registered` | Register the three providers once before `terraform apply` (commands in section 7). Terraform provider auto-registration is deliberately disabled so a plan cannot mutate provider state. |
| Region policy | Policy assignment `sys.regionrestriction` ("Allowed resource deployment regions", enforcement `Default`) allows only `switzerlandnorth`, `denmarkeast`, `norwayeast`, `uaenorth`, `belgiumcentral` | `location` defaults to `denmarkeast` and variable validation accepts only these five names. |
| VM SKUs | `az vm list-skus` in the allowed regions found `Standard_B1ms` (1 vCPU, 2 GiB, max 2 data disks, PremiumIO capable, unzoned, no restrictions) listed in `denmarkeast`; the other allowed regions did not list B1ms as available | **Region: Denmark East (`denmarkeast`)**. **VM: `Standard_B1ms`** — smallest practical B-series size for Ubuntu + Docker + Gunicorn (2 workers × 4 threads). B1s/B1ls have 1 GiB/0.5 GiB, too tight for building and running the image. |
| OS image | Canonical Ubuntu 24.04 LTS `ubuntu-24_04-lts` / `server`, x64, latest listed in Denmark East was `24.04.202612110` | Pin `Canonical` / `ubuntu-24_04-lts` / `server` / `24.04.202612110`, Gen2-compatible x64. |
| Compute quota | `az vm list-usage --location denmarkeast` returned `[]` because Compute is not registered | **Quota unknown — blocker/check before apply** (section 9). |
| Existing resources | No resource groups and no CloudVault containers/volumes were present | No existing workload is touched. |

### Chosen network and storage parameters

| Parameter | Value | Reason |
| --- | --- | --- |
| VNet | `10.20.0.0/16` | Private RFC1918 space with room for public, private, and future subnets. |
| Public subnet | `10.20.1.0/24` | Hosts the CloudVault VM NIC; has `Microsoft.Storage` service endpoint. |
| Private subnet | `10.20.2.0/24` | Reserved for future private workloads (for example a private endpoint or bastion); has restrictive NSG. No paid resource is placed there in this demo. |
| SSH ingress | TCP `22` only from `ssh_allowed_cidr` (required, `/32` recommended) | No `0.0.0.0/0` or `Internet` allow rule. |
| App ingress | TCP `8080` only from `app_allowed_cidr` (required, `/32` recommended) | CloudVault has no authentication; NSG source restriction is the compensating control. No `0.0.0.0/0` allow rule. |
| Other ingress | Explicit deny at priority `4096` on both NSGs; private NSG also denies `Internet` | Default-deny posture; Azure built-in rules remain below priority 4096. |
| OS disk | `StandardSSD_LRS`, 30 GiB | Low-cost managed OS disk with predictable performance. |
| Data disk | `StandardSSD_LRS`, 32 GiB (E4 tier), LUN 10, caching `None` | Separate persistent disk for `/data`; 32 GiB is the smallest Standard SSD tier. Caching `None` avoids host-cache data-loss risk. |
| Snapshot | Baseline Terraform snapshot plus CLI on-demand snapshots | Baseline resource is created by Terraform; post-upload snapshot and restore drill use Azure CLI. |
| Storage account | `StorageV2`, Standard, LRS, Hot, TLS 1.2, HTTPS only, shared key **disabled**, public blob access **disabled**, firewall default **Deny** | Lowest-cost storage with no anonymous access and no account-key path. |
| Blob container | `cloudvault-blobs`, access `private` | Created with Microsoft Entra ID because shared key is disabled. |
| Storage network | Allowed IPs: admin CIDRs + VM static public IP `/32`; allowed subnet: public subnet via `Microsoft.Storage` service endpoint | Only admin workstation and CloudVault VM can reach Blob data plane. |
| RBAC | Deployer/operator: `Storage Blob Data Contributor` on the storage account. VM system-assigned identity: `Storage Blob Data Contributor` on the container only | No account keys, no subscription/RG Owner role for the VM identity. `Storage Blob Data Contributor` already includes `generateUserDelegationKey/action` (verified with read-only `az role definition list`), so no separate `Storage Blob Delegator` assignment is needed for user-delegation SAS. |

> **Important:** `compose.azure.yaml` replaces the repository's Compose named
> volume with a bind mount `/data:/data`. The VM's cloud-init script formats the
> attached managed disk, mounts it at `/data` via `/etc/fstab` (by UUID), and
> changes `/data` ownership to UID/GID `10001` to match the CloudVault container
> user. This keeps uploaded application files on the Azure Managed Disk, not on
> the ephemeral OS layer.

## 2. Architecture

```mermaid
flowchart LR
    Admin["Admin workstation<br/>SSH + HTTP from one admin CIDR"]

    subgraph RG["Azure Resource Group — Denmark East"]
      subgraph VNET["VNet 10.20.0.0/16"]
        subgraph PUB["Public subnet 10.20.1.0/24"]
          NSGPUB["Public NSG<br/>allow 22/8080 only from admin CIDR<br/>deny all other inbound"]
          VM["Linux VM Standard_B1ms<br/>Ubuntu 24.04 LTS<br/>Docker + CloudVault (Gunicorn :8080)"]
          OS["OS disk<br/>StandardSSD_LRS 30 GiB"]
          DATA[("Data disk — LUN 10<br/>StandardSSD_LRS 32 GiB<br/>mounted at /data")]
          SNAP["Baseline snapshot<br/>(Terraform)"]
          VM --- OS
          VM --- DATA
          DATA -. snapshot .-> SNAP
        end
        subgraph PRIV["Private subnet 10.20.2.0/24 (reserved)"]
          NSGPRIV["Private NSG<br/>allow VNet inbound<br/>deny Internet / other inbound"]
        end
      end
      ST["Storage Account — Standard LRS Hot<br/>TLS 1.2+, HTTPS only, Shared Key off<br/>firewall default Deny"]
      BLOB[("Private container<br/>cloudvault-blobs")]
      ST --- BLOB
      MI["VM system-assigned managed identity"]
      MI -->|"Storage Blob Data Contributor<br/>container scope only"| BLOB
      DEP["Deployer/operator principal"] -->|"Storage Blob Data Contributor<br/>account scope; user-delegation SAS"| BLOB
    end

    PIP["Standard static public IP"] --> Admin
    Admin -->|"22/tcp, 8080/tcp"| PIP
    PIP --> NSGPUB
    NSGPUB --> VM
    VM -->|"Microsoft.Storage service endpoint<br/>or public endpoint allowed by firewall"| ST
```

The AWS equivalent of this design is a VPC with a public subnet/EC2 instance
and a private subnet, a security group allowing only the admin `/32`, a gp3 EBS
volume plus EBS snapshot, an S3 bucket with Block Public Access, an IAM role on
an EC2 instance profile scoped to that bucket, and a presigned URL. Section 11
compares the services practically.

## 3. Requirement-to-resource mapping

| Assignment requirement | Terraform / operational implementation | Where |
| --- | --- | --- |
| 1. Azure Linux VM running CloudVault Docker app | `azurerm_linux_virtual_machine` (`Standard_B1ms`, Ubuntu 24.04 LTS) with cloud-init installing Docker Engine + Compose plugin; `compose.azure.yaml` builds/runs the existing CloudVault Dockerfile on port 8080 | `main.tf`, `cloud-init.yaml.tftpl`, `compose.azure.yaml` |
| 2. VNet with public and private subnets, NSGs, restricted admin access, AWS comparison | VNet `10.20.0.0/16`, public `10.20.1.0/24`, private `10.20.2.0/24`; public NSG allows TCP 22 and 8080 only from admin CIDRs and denies everything else; private NSG denies Internet/other inbound; variables reject `0.0.0.0/0`; AWS comparison in section 11 | `main.tf`, `variables.tf`, section 11 |
| 3. Managed Disk with persistent data, snapshot, recovery | 32 GiB `StandardSSD_LRS` data disk at LUN 10; cloud-init mounts it at `/data` and sets UID 10001; `compose.azure.yaml` bind-mounts `/data`; baseline `azurerm_snapshot`; CLI runbook creates post-upload snapshot, restores a new disk, attaches it read-only at LUN 11, and compares file contents | `main.tf`, `cloud-init.yaml.tftpl`, `compose.azure.yaml`, sections 7.5–7.6 |
| 4. Storage Account + Blob container upload/download + secure SAS | Standard StorageV2 LRS Hot account with shared key disabled, public access disabled, TLS 1.2, HTTPS only, firewall Deny + selected admin IPs/public subnet endpoint; private container; upload via Entra ID and SAS upload; download via short-lived read-only user-delegation SAS over HTTPS | `main.tf`, sections 7.7–7.8 |
| 5. RBAC with least privilege | Deployer gets `Storage Blob Data Contributor` scoped to the one storage account (also needed for Entra ID container creation and user-delegation SAS); VM managed identity gets the same role scoped to the container only; no storage account keys are enabled | `main.tf`, outputs `deployer_object_id`, `vm_identity_principal_id` |
| 6. At least 3 Azure CLI operations across 2 services | Compute: `az snapshot create`, `az disk create`, `az vm disk attach/detach`. Storage: `az storage blob upload`, `az storage blob generate-sas`, download via SAS with `curl`, `az storage blob list`. Optional Network verification: `az network nsg rule list` | Section 7 |
| 7. AWS vs Azure practical comparison | Service-by-service table covering VNet/VPC, NSG/SG, VM/EC2, Managed Disk/EBS, Snapshot/EBS Snapshot, Blob/S3, SAS/Presigned URL, Entra RBAC/IAM, managed identity/instance profile, CLI equivalents, and practical differences | Section 11 |
| 8. Final report, diagram, screenshots, source, 5–8 minute demo video | Architecture diagram above; evidence capture checklist and report/demo outline in section 12; source/config is this directory plus existing CloudVault files | Section 12, to be completed after approved deployment |

## 4. Files in this directory

| File | Purpose |
| --- | --- |
| `versions.tf` | Terraform/provider pins (`azurerm ~> 5.16`, `random`, `time`), AzureRM provider configuration, `storage_use_azuread = true`. |
| `variables.tf` | All inputs, defaults, and validations (region allow-list, CIDR not `/0`, prefix/name constraints, sizes). |
| `main.tf` | Resource group, VNet, subnets, NSGs, public IP, NIC, Linux VM, managed data disk, attachment, baseline snapshot, storage account, RBAC assignments, private blob container. |
| `outputs.tf` | Names, IPs, URL, SSH command, disk/snapshot/storage names, blob endpoint, principal IDs. No secrets. |
| `cloud-init.yaml.tftpl` | First-boot script: wait for LUN 10, format/mount `/data`, set UID/GID 10001, install Docker Engine + Compose plugin. |
| `compose.azure.yaml` | Azure VM Compose file reusing CloudVault's existing Dockerfile, with `/data:/data` bind mount and health check. |
| `terraform.tfvars.example` | Example inputs with placeholders; no real values or secrets. |
| `.terraform.lock.hcl` | Provider lock file from offline `terraform init` (azurerm 5.16.0, random 3.9.1, time 0.14.2). |
| `.gitignore` | Keeps state, plans, `.terraform/`, and `terraform.tfvars` out of version control. |

Key required inputs (all must be supplied at run time; see section 7):

- `ssh_public_key` — public key only, via `TF_VAR_ssh_public_key`.
- `ssh_allowed_cidr` — admin workstation `/32` (not `0.0.0.0/0`).
- `app_allowed_cidr` — admin workstation `/32` (not `0.0.0.0/0`).
- `subscription_id` — optional variable; pass through `TF_VAR_subscription_id` from `az account show` or leave null to use the CLI default. Never hardcode it.

## 5. Security controls and limitations

Controls implemented:

- No NSG allow rule references `0.0.0.0/0`, `Internet`, or `*` as source for SSH or CloudVault; variable validation rejects `/0`.
- SSH key authentication only (`disable_password_authentication = true`); no password is set.
- CloudVault runs in the existing non-root container user (UID/GID `10001`), unchanged.
- Storage account: shared key disabled, anonymous blob access disabled, TLS 1.2 minimum, HTTPS only, network firewall default Deny with only admin CIDRs, the VM's static public IP, and the public subnet's storage service endpoint.
- Blob container is private; SAS tokens are created only at demo time with short expiry, least permissions, and `--https-only`; they are not stored in files, Terraform, or the repository.
- VM identity has data-plane access to one container only and no account keys.
- Terraform state and variable files are git-ignored; no subscription ID, credential, or secret is in the configuration.

Limitations (intentional for this assignment; do not expand scope without approval):

- CloudVault has **no application authentication** and the demo uses HTTP on port 8080. Protection is the NSG source allow-list. Do not widen `app_allowed_cidr` beyond your workstation `/32`.
- There is no TLS reverse proxy, WAF, Bastion, VPN, NAT Gateway, or private endpoint in this design (extra cost/scope).
- The private subnet is created and protected but intentionally hosts no resource to avoid extra cost.
- The configured storage firewall allows the admin CIDR and VM public IP; `public_network_access` remains `Enabled` with default Deny as a selected-networks firewall. A private-endpoint-only design would require private DNS and private connectivity from the admin workstation (for example VPN/Bastion) and is out of scope.
- The signed-in user already has subscription `Owner`; Terraform does not and cannot reduce that existing assignment. See section 9.
- Snapshots and CLI-created recovery disks are billed separately and, for CLI-created resources, are outside Terraform state. Delete them before `terraform destroy`.

## 6. Cost estimates (short demonstration, USD)

Source: Azure Retail Prices API queried 2026-12-17 for `denmarkeast`, pay-as-you-go
USD, excluding tax, free-tier credits, and data-transfer charges. Prices change;
verify in the Azure Pricing Calculator/portal before approval.

| Component | Configuration | Unit price found | Approx. monthly if left running | Approx. 4-hour demo |
| --- | --- | --- | --- | --- |
| Linux VM | `Standard_B1ms`, 1 vCPU / 2 GiB | **Proxy:** no Denmark East B-series price returned by Retail API. Nearby allowed-region B1ms Linux prices: `$0.0264/hr` (Norway East, Switzerland North) and `$0.024/hr` (West Europe) | `$17.52–$19.27` (730 h) | `$0.10–$0.11` |
| Standard static public IP | Standard IPv4 static | `$0.005/hr` | `$3.65` | `$0.02` |
| OS managed disk | Standard SSD E4 (32 GiB tier; 30 GiB configured), LRS | `E4 LRS Disk` `$2.40/mo` + `E4 LRS Disk Mount` `$0.337339/mo` | `$2.74` | `$0.015` |
| Data managed disk | Standard SSD E4, 32 GiB, LRS | Same E4 LRS meters | `$2.74` | `$0.015` |
| Baseline snapshot | Empty 32 GiB disk snapshot | Standard HDD snapshot `$0.05/GB-mo` or Standard SSD snapshot `$0.145/GB-mo` (used data billed) | `~$0` for empty baseline; on-demand full snapshot worst case `$1.60–$4.64` | negligible for small uploaded file |
| Storage account + blob | StorageV2 Standard LRS Hot; tiny test blobs | Hot LRS data stored approx. `$0.018–$0.0196/GB-mo`; writes `$0.054/10K`, reads `$0.0043/10K` | `< $0.05` for demo-sized data | `< $0.01` |
| Bandwidth | Tiny test uploads/downloads | First 100 GB/month outbound typically free; not modelled | negligible | negligible |
| **Total** | | | **approx. `$26.65–$28.45/month`** (VM proxy range, empty/near-empty baseline snapshot; up to about `$33.09/month` only if a worst-case full-disk snapshot is retained) | **approx. `$0.15–$0.16`** |

Cost uncertainties and cautions:

- The Denmark East Retail API returned no price row for `Standard_B1ms` (or other B-series there) even though `az vm list-skus` lists `Standard_B1ms` as available with no restrictions. Treat the VM line as a planning estimate until confirmed in the portal or after a short `az consumption usage list` check. The disk, public IP, and storage prices are directly from Denmark East price rows.
- `E4 LRS Disk Mount` is a separate Retail API meter effective 2026-01-01 and is included conservatively for both disks; check whether it applies to your offer.
- Snapshot costs depend on used data, snapshot SKU/incremental settings, and how long the snapshot is retained. A post-upload snapshot of a nearly empty 32 GiB disk will be much less than the worst-case full-disk figures.
- VM compute charges stop when the VM is deallocated, but disks, the static Standard public IP, snapshots, and stored blobs continue to bill until deleted. Use `terraform destroy` and delete CLI-created snapshots/disks after capturing evidence.
- The subscription is Azure for Students; applicable credit/offer prices may differ. No cost was incurred during read-only discovery, but deployment will consume credit/quota.

## 7. Exact deployment commands (for later execution — not run yet)

These commands are written for execution from this project on Linux with Azure CLI
logged in. Run only after reviewing and approving section 13. They are not run by
this task.

### 7.1 Preflight and one-time provider registration (mutating subscription metadata)

```bash
az account show --query "{name:name,state:state,isDefault:isDefault,user:user.name}" -o table
az policy assignment show -n sys.regionrestriction \
  --query "parameters.listOfAllowedLocations.value" -o json

# Requires approval: registers the three unregistered resource providers.
az provider register --namespace Microsoft.Compute --wait
az provider register --namespace Microsoft.Network --wait
az provider register --namespace Microsoft.Storage --wait
az provider show -n Microsoft.Compute --query registrationState -o tsv
az provider show -n Microsoft.Network --query registrationState -o tsv
az provider show -n Microsoft.Storage --query registrationState -o tsv

# Read-only quota check after registration. Confirm Standard BSv2/BS-family and
# regional vCPU limits allow at least one Standard_B1ms VM in Denmark East.
az vm list-usage --location denmarkeast --query \
  "[?name.value=='cores' || contains(name.value,'standardBSFamily') || contains(name.value,'Total Regional vCPUs')].{name:name.localizedValue,current:currentValue,limit:limit}" \
  -o table
```

If quota for `standardBSFamily` or regional vCPUs is zero/too low, request a
quota increase or stop and choose an approved alternative region/SKU before
applying.

### 7.2 Supply inputs without writing secrets to files

```bash
export APP_DIR="/data/Projects/Web/azure-cloud-bonus"
export TF_DIR="$APP_DIR/infra/azure"
export ADMIN_USER="azureuser"
export RG="cloudvault-rg"

cd "$TF_DIR"
terraform init
terraform fmt -check -recursive
terraform validate

# Non-committed runtime inputs only:
export TF_VAR_subscription_id="$(az account show --query id -o tsv)"
export MY_IP="$(curl -4 -fsS https://ifconfig.me)/32"
# Use your own existing public key. Create one locally first if needed:
#   ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""
export TF_VAR_ssh_public_key="$(cat ~/.ssh/id_rsa.pub)"
export TF_VAR_ssh_allowed_cidr="$MY_IP"
export TF_VAR_app_allowed_cidr="$MY_IP"
printf 'Your current IP used for NSG/storage allow-list: %s\n' "$MY_IP"
```

Do not use `0.0.0.0/0`. If your public IP changes later, update the CIDRs and
re-plan (or update NSG/storage rules) from the new IP only.

### 7.3 Plan and apply (creates billable Azure resources)

```bash
cd "$TF_DIR"
terraform plan -out=tfplan
terraform show -no-color tfplan
# Review: location=denmarkeast, VM=Standard_B1ms, no NSG allow rule from
# 0.0.0.0/0, one storage account, shared key disabled, private container.
terraform apply tfplan
```

After apply, collect outputs (re-used below):

```bash
export RG="$(terraform -chdir="$TF_DIR" output -raw resource_group_name)"
export VM_NAME="$(terraform -chdir="$TF_DIR" output -raw vm_name)"
export VM_IP="$(terraform -chdir="$TF_DIR" output -raw vm_public_ip)"
export DISK="$(terraform -chdir="$TF_DIR" output -raw data_disk_name)"
export SNAP_BASE="$(terraform -chdir="$TF_DIR" output -raw baseline_snapshot_name)"
export STORAGE="$(terraform -chdir="$TF_DIR" output -raw storage_account_name)"
export CONTAINER="$(terraform -chdir="$TF_DIR" output -raw storage_container_name)"
export BLOB_ENDPOINT="$(terraform -chdir="$TF_DIR" output -raw blob_endpoint)"
terraform -chdir="$TF_DIR" output
```

### 7.4 Wait for cloud-init, deploy CloudVault on the VM, test app

```bash
# Wait for cloud-init (Docker install + data disk mount), then verify prerequisites.
ssh -o StrictHostKeyChecking=accept-new "$ADMIN_USER@$VM_IP" \
  'cloud-init status --wait; cat /var/log/cloudvault-bootstrap.done; sudo docker --version; sudo docker compose version; findmnt /data; ls -ld /data; lsblk -f'

# Copy only the existing application files plus the Azure Compose file.
cd "$APP_DIR"
ssh "$ADMIN_USER@$VM_IP" 'rm -rf ~/cloudvault && mkdir -p ~/cloudvault/templates'
scp Dockerfile requirements.txt app.py "$ADMIN_USER@$VM_IP":~/cloudvault/
scp templates/index.html "$ADMIN_USER@$VM_IP":~/cloudvault/templates/
scp infra/azure/compose.azure.yaml "$ADMIN_USER@$VM_IP":~/cloudvault/compose.yaml

# Build and run the existing CloudVault Dockerfile on the VM.
ssh "$ADMIN_USER@$VM_IP" 'cd ~/cloudvault && sudo docker compose -f compose.yaml up -d --build && sudo docker compose ps'

# Health, application upload/download, and managed-disk mount checks.
curl -fsS "http://$VM_IP:8080/health"; echo
printf 'cloudvault azure demo\n' > /tmp/cv-demo.txt
curl -sS -o /dev/null -w 'upload HTTP %{http_code}\n' \
  -F "file=@/tmp/cv-demo.txt;filename=cv-demo.txt" "http://$VM_IP:8080/upload"
curl -fsS "http://$VM_IP:8080/files/cv-demo.txt" -o /tmp/cv-demo-downloaded.txt
cmp /tmp/cv-demo.txt /tmp/cv-demo-downloaded.txt && echo 'APP_CONTENTS_MATCH'
ssh "$ADMIN_USER@$VM_IP" \
  'ls -la /data; sudo docker inspect --format "{{range .Mounts}}{{.Source}} -> {{.Destination}} ({{.Type}}){{println}}{{end}}" cloudvault'
```

Expected: `{"status":"ok"}`, upload `303`, download `200`, matching contents, and a `/data -> /data (bind)` mount sourced from the VM's formatted managed data disk.

### 7.5 Azure CLI operation — Compute: snapshot and recovery drill

```bash
# Create a crash-consistent snapshot after the test upload.
DISK_ID="$(az disk show -g "$RG" -n "$DISK" --query id -o tsv)"
SNAP="cloudvault-data-snap-$(date -u +%Y%m%d%H%M%S)"
az snapshot create -g "$RG" -n "$SNAP" --source "$DISK_ID" --sku Standard_LRS \
  --tags project=CloudVault purpose=recovery-demo
az snapshot show -g "$RG" -n "$SNAP" \
  --query "{name:name,diskSizeGb:diskSizeGb,timeCreated:timeCreated,provisioningState:provisioningState}" -o table

# Restore the snapshot into a new managed disk, attach read-only side-by-side,
# and prove the uploaded file exists on the recovered disk.
SNAP_ID="$(az snapshot show -g "$RG" -n "$SNAP" --query id -o tsv)"
RECOVER_DISK="${DISK}-recovered"
az disk create -g "$RG" -n "$RECOVER_DISK" --source "$SNAP_ID" \
  --sku StandardSSD_LRS --tags project=CloudVault purpose=recovery-demo
az vm disk attach -g "$RG" --vm-name "$VM_NAME" --name "$RECOVER_DISK" --lun 11
ssh "$ADMIN_USER@$VM_IP" 'for i in $(seq 1 60); do [ -b /dev/disk/azure/scsi1/lun11 ] && break; sleep 2; done; sudo mkdir -p /mnt/recovered; sudo mount -o ro /dev/disk/azure/scsi1/lun11 /mnt/recovered; sudo cmp /mnt/recovered/cv-demo.txt /data/cv-demo.txt && echo RECOVERY_VERIFIED; sudo ls -la /mnt/recovered; sudo umount /mnt/recovered'
az vm disk detach -g "$RG" --vm-name "$VM_NAME" --name "$RECOVER_DISK"
```

This demonstrates a non-destructive recovery: the recovered disk is attached at LUN 11 (the B1ms supports two data disks), mounted read-only, and compared with `/data`, then detached. The CLI-created `$RECOVER_DISK` and `$SNAP` are not Terraform-managed; delete them in cleanup.

### 7.6 Azure CLI operation — Storage: upload/download with Entra ID and secure user-delegation SAS

```bash
printf 'cloudvault blob demo\n' > /tmp/cv-blob.txt

# Upload using Microsoft Entra ID (no account key; role assignment required).
az storage blob upload --account-name "$STORAGE" --container-name "$CONTAINER" \
  --name cv-blob.txt --file /tmp/cv-blob.txt --auth-mode login --overwrite --only-show-errors

# Upload a second blob using a short-lived write/create-only user-delegation SAS.
EXPIRY_WRITE="$(date -u -d '+10 minutes' +%Y-%m-%dT%H:%MZ)"
WRITE_SAS="$(az storage blob generate-sas --account-name "$STORAGE" \
  --container-name "$CONTAINER" --name cv-blob-sas.txt --permissions cw \
  --expiry "$EXPIRY_WRITE" --https-only --auth-mode login --as-user -o tsv)"
az storage blob upload --account-name "$STORAGE" --container-name "$CONTAINER" \
  --name cv-blob-sas.txt --file /tmp/cv-blob.txt --sas-token "$WRITE_SAS" \
  --overwrite --only-show-errors

# Download using a 15-minute read-only user-delegation SAS (not echoed/stored).
EXPIRY_READ="$(date -u -d '+15 minutes' +%Y-%m-%dT%H:%MZ)"
READ_SAS="$(az storage blob generate-sas --account-name "$STORAGE" \
  --container-name "$CONTAINER" --name cv-blob.txt --permissions r \
  --expiry "$EXPIRY_READ" --https-only --auth-mode login --as-user -o tsv)"
curl -fsS "${BLOB_ENDPOINT}${CONTAINER}/cv-blob.txt?${READ_SAS}" -o /tmp/cv-blob-downloaded.txt
cmp /tmp/cv-blob.txt /tmp/cv-blob-downloaded.txt && echo BLOB_CONTENTS_MATCH

az storage blob list --account-name "$STORAGE" --container-name "$CONTAINER" \
  --auth-mode login --query "[].{name:name,size:properties.contentLength}" -o table
unset WRITE_SAS READ_SAS
```

These are Azure CLI operations across **Microsoft.Storage** (`az storage blob upload/list/generate-sas`) and **Microsoft.Compute** (`az snapshot create`, `az disk create`, `az vm disk attach/detach`) — well over the required three operations across two services. On-screen recordings should hide SAS values; they are short-lived secrets generated at runtime.

### 7.7 Verification commands (read-only)

```bash
# Public NSG: expect only admin-CIDR allow rules for 22/8080 plus explicit denies.
az network nsg rule list -g "$RG" --nsg-name "$(terraform -chdir="$TF_DIR" output -raw public_nsg_name)" \
  --query "sort_by([].{priority:priority,name:name,access:access,direction:direction,source:sourceAddressPrefix,port:destinationPortRange}, &priority)" -o table

# Storage security settings: expect false/false, TLS1_2, Deny, selected IPs/subnet.
az storage account show -g "$RG" -n "$STORAGE" \
  --query "{allowBlobPublicAccess:allowBlobPublicAccess,allowSharedKeyAccess:allowSharedKeyAccess,minimumTlsVersion:minimumTlsVersion,enableHttpsTrafficOnly:enableHttpsTrafficOnly,defaultAction:networkRuleSet.defaultAction,ipRules:networkRuleSet.ipRules[].ipAddressOrRange,subnetIds:networkRuleSet.virtualNetworkRules[].virtualNetworkResourceId}" -o json

# RBAC assignments on the storage account and for the VM identity.
az role assignment list --scope "$(az storage account show -g "$RG" -n "$STORAGE" --query id -o tsv)" \
  --query "[].{principalId:principalId,principalType:principalType,role:roleDefinitionName,scope:scope}" -o table
az role assignment list --assignee "$(terraform -chdir="$TF_DIR" output -raw vm_identity_principal_id)" --all \
  --query "[].{role:roleDefinitionName,scope:scope}" -o table

# VM summary.
az vm show -d -g "$RG" -n "$VM_NAME" \
  --query "{name:name,size:hardwareProfile.vmSize,publicIps:publicIps,privateIps:privateIps,powerState:powerState}" -o json
```

### 7.8 Cleanup after the demo (destructive — requires approval)

```bash
# Remove resources created by Azure CLI that are not in Terraform state.
az disk delete -g "$RG" -n "$RECOVER_DISK" --yes
az snapshot delete -g "$RG" -n "$SNAP"

# Destroy everything Terraform created (VM, disks, baseline snapshot, network,
# storage, RBAC assignments, resource group). All CloudVault data is deleted.
cd "$TF_DIR"
terraform destroy

# Confirm the resource group is gone.
az group exists -n "$RG"
rm -f /tmp/cv-demo.txt /tmp/cv-demo-downloaded.txt /tmp/cv-blob.txt /tmp/cv-blob-downloaded.txt
```

If `$RECOVER_DISK` is still attached for any reason, run
`az vm disk detach -g "$RG" --vm-name "$VM_NAME" --name "$RECOVER_DISK"` before deleting it.
If any other non-Terraform resources were created in `$RG`, delete them first;
the provider's resource-group deletion guard will otherwise block `terraform destroy`.

## 8. Validation performed for this preparation task

- `terraform fmt -recursive` and `terraform validate` using Terraform `1.17.3` with provider `hashicorp/azurerm` `5.16.0` (offline validation; see final task report for actual command result).
- Python/shell checks of `cloud-init.yaml.tftpl` and `compose.azure.yaml` syntax (no Azure calls).
- No `terraform plan`, `terraform apply`, provider registration, resource creation, `az snapshot create`, blob upload, or SAS generation was executed.
- Existing CloudVault application files were not modified; all new files are under `infra/azure/`.

## 9. Quotas, permissions, region blockers, and uncertainties

1. **Resource providers are not registered.** `Microsoft.Compute`, `Microsoft.Network`, and `Microsoft.Storage` are `NotRegistered`. `terraform apply` will fail until they are registered. The current Owner assignment can register them, but registration is a subscription change and requires approval.
2. **Compute quota is unknown.** Because Compute is unregistered, `az vm list-usage --location denmarkeast` returns `[]`. Azure for Students may have a low/zero regional vCPU or `standardBSFamily` limit. Check after registration; request an increase if needed. Also confirm the VM SKU is permitted for the subscription (list-skus showed no restrictions, but quota still applies).
3. **Region policy limits choices.** Only `switzerlandnorth`, `denmarkeast`, `norwayeast`, `uaenorth`, `belgiumcentral` are allowed. `denmarkeast` is selected because it is the only allowed region where `az vm list-skus` listed `Standard_B1ms` with no restrictions. Changing region requires re-checking SKU/image availability and quotas; the provider validation only allows the five policy-approved names.
4. **VM price uncertainty.** Azure Retail Prices API did not return B-series prices for Denmark East. The estimate uses nearby-region B1ms Linux prices. Verify actual Denmark East price in the portal/calculator before approving spend.
5. **Image pin.** The pinned Ubuntu image version `24.04.202612110` was the latest `ubuntu-24_04-lts/server` x64 version listed in Denmark East on 2026-12-17. `az vm image show --version latest` failed with `InvalidParameter`, so pinning came from `az vm image list --all`. If deployment happens later and the version is unavailable, update `vm_image_version` after re-listing images.
6. **Existing Owner assignment.** The deploying user is Owner at subscription scope. Least privilege for ongoing operations is only partially achieved because this existing assignment is broader than needed and is outside Terraform. For a real deployment, use a scoped deployer identity (for example Contributor + User Access Administrator on the target RG) and keep day-to-day access to the blob roles created here.
7. **RBAC propagation.** Terraform waits 60 seconds after creating the deployer's `Storage Blob Data Contributor` assignment before creating the container via Entra ID. If Azure RBAC propagation is slower, the container creation can fail with `403`; wait and re-run `terraform apply`. Creating the role assignment requires Owner/User Access Administrator permissions at the storage account scope.
8. **Provider registration and name check API behavior.** `az storage account check-name` returned `SubscriptionNotFound` while Storage was unregistered; a globally unique name will still be verified by Azure at apply. `random_string` suffix reduces collision risk. Re-run apply if a rare name collision occurs.
9. **No remote Terraform backend.** State is local (`terraform.tfstate`), git-ignored. It contains resource metadata and the cloud-init/public key/template data, but no private key or SAS token. For team use, move state to an approved encrypted backend; that adds bootstrap resources outside this assignment.
10. **Outbound internet during provisioning.** Cloud-init pulls Docker packages from Docker's apt repository and the Dockerfile pulls `python:3.12.16-slim` plus Python packages. NSG default outbound allows this; if outbound access is restricted or Docker Hub is unavailable, provisioning fails. No NAT Gateway or proxy is added to keep cost/scope down.
11. **Not tested live.** Per safety constraints, no resources exist and no in-VM/in-container test was run. Live persistence, recovery, SAS, and NSG tests must be performed only after approval.
12. **Demo application security.** CloudVault has no authentication or TLS. Keep `app_allowed_cidr` restricted to the admin IP; do not put credentials or private data in the demo uploads. Removing the NSG restriction would expose unauthenticated file upload/download to the internet.

## 10. Terraform inputs/outputs quick reference

Inputs defined in `variables.tf`: `subscription_id` (null), `location`, `name_prefix`, `tags`, `admin_username`, `ssh_public_key` (required), `ssh_allowed_cidr` (required), `app_allowed_cidr` (required), `vnet_address_space`, `public_subnet_prefix`, `private_subnet_prefix`, `vm_size`, `vm_image_publisher`, `vm_image_offer`, `vm_image_sku`, `vm_image_version`, `os_disk_size_gb`, `data_disk_size_gb`, `data_disk_storage_account_type`, `storage_account_prefix`, `storage_replication_type`, `storage_container_name`.

Outputs in `outputs.tf`: `resource_group_name`, `location`, `vm_name`, `vm_size`, `vm_public_ip`, `vm_private_ip`, `ssh_command`, `cloudvault_url`, `vnet_name`, `vnet_address_space`, `public_subnet_name`, `public_subnet_prefix`, `private_subnet_name`, `private_subnet_prefix`, `public_nsg_name`, `private_nsg_name`, `data_disk_name`, `data_disk_lun`, `data_disk_size_gb`, `baseline_snapshot_name`, `storage_account_name`, `storage_container_name`, `blob_endpoint`, `deployer_object_id`, `vm_identity_principal_id`.

## 11. AWS vs Azure practical comparison

| Concern | AWS equivalent | Azure implementation here | Practical comparison |
| --- | --- | --- | --- |
| Virtual network | VPC + public/private subnets, route tables, Internet Gateway/NAT Gateway | VNet `10.20.0.0/16` with public/private `/24` subnets; public subnet has a storage service endpoint | Concepts map closely. AWS public subnets need an IGW route; Azure public access is via a public IP on the NIC and effective routes. AWS NAT Gateway is an extra paid component; Azure would use NAT Gateway or default outbound. |
| Firewall | Security Groups (stateful, allow rules only) attached to ENIs; optional stateless NACLs on subnets | NSGs (stateful, allow and deny) associated with subnets | Azure NSGs support explicit Deny rules and subnet-level association; AWS SGs are allow-only and ENI-scoped, so the explicit deny in this design is natural in Azure. Both are stateful for return traffic. |
| Linux VM | EC2 instance (`t3.small`/`t4g.small` are rough burstable analogues; specs differ) | `Standard_B1ms` (1 vCPU, 2 GiB), burstable B-series | Both are low-cost burstable VMs. AWS has many instance families and AMI IDs per region; Azure uses a size SKU plus publisher/offer/SKU/version image reference. Exact vCPU/RAM ratios differ, so compare specs, not names. |
| OS image | Region-specific AMI ID (Canonical Ubuntu 24.04) | `Canonical` / `ubuntu-24_04-lts` / `server` / pinned version | Azure image references are portable across regions (if the version exists); AWS AMI IDs are region-specific and must be looked up per region. |
| Block storage | EBS volume (for example gp3) | Azure Managed Disk (`StandardSSD_LRS`) | Both are network-attached block devices persisted independently of the VM. Azure manages disk SKU/size directly; AWS volumes are Availability Zone-scoped and snapshots are regional. StandardSSD_LRS is Azure's mid-tier SSD, roughly comparable to a low-end gp3 baseline for this tiny demo. |
| Disk snapshot | EBS Snapshot (incremental, stored in S3-backed service) | Azure Snapshot (`azurerm_snapshot` baseline + CLI snapshots) | Both restore to a new volume/disk. Azure snapshots can be Standard HDD/SSD SKUs with different prices; AWS snapshots are incremental and restore into a new EBS volume. Our safe drill attaches a recovered Azure disk at LUN 11 read-only before detaching it. |
| Object storage | S3 bucket with prefixes and Block Public Access | StorageV2 account + private Blob container | S3 bucket names are globally unique; Azure's globally unique name is the storage account, with containers inside it. Azure container access is private and nested public access is disabled; AWS uses Block Public Access + bucket policy. |
| Temporary delegated access | S3 presigned URL (SigV4, tied to IAM credentials/role, expiry) | User-delegation SAS signed with Entra ID-issued user delegation key, short expiry, `--https-only`, scoped permissions | Both give time-limited HTTPS access without exposing long-term keys. Azure's user-delegation SAS works with shared key disabled, so no account key is needed; AWS presigned URLs rely on temporary or long-term IAM credentials, so prefer an IAM role/instance profile. |
| Identity / RBAC | IAM users/roles/policies; EC2 instance profile | Microsoft Entra ID + Azure RBAC role assignments; VM system-assigned managed identity | Azure separates control-plane RBAC from data-plane roles (explicit `Storage Blob Data Contributor` needed) and can require propagation time. AWS IAM policies are attached to roles/users and evaluated directly; instance profiles provide VM credentials. Both support scope-based least privilege. |
| Network path to object storage | S3 gateway VPC endpoint + bucket policy (or interface endpoint) | `Microsoft.Storage` service endpoint on public subnet + storage firewall allow-list | Both provide a private backbone path from the VNet without internet routing. AWS gateway endpoints are free; Azure service endpoints are free but grant subnet-wide access, while the storage firewall also allows the admin IP for local CLI operations. |
| CLI operations | `aws ec2 describe-instances`, `aws ebs create-snapshot`, `aws ec2 create-volume`, `aws s3 cp`, `aws s3 presign` | `az vm show`, `az snapshot create`, `az disk create`, `az storage blob upload`, `az storage blob generate-sas` | Both are service-specific command groups using the same authenticated session. Azure CLI can use `--auth-mode login` and `--as-user` for Entra ID data-plane operations; AWS CLI relies on IAM credentials/roles. |
| Guardrails/cost control | Service Control Policies, budgets, tagging, IAM conditions | Subscription policy (`sys.regionrestriction`), Azure RBAC, tags, resource-group deletion guard, `terraform destroy` | Both support policy-based region restrictions. In this environment we had to obey an Azure Policy allow-list and unregistered providers, which is a practical governance difference from a fresh AWS account. |

## 12. Evidence, report, and 5–8 minute demo video checklist (after approval)

Final report (4–6 pages) suggested structure:

1. **Introduction and architecture** — reuse section 2 diagram; state region/SKU rationale.
2. **Requirement mapping** — table from section 3 with deployed resource names.
3. **Implementation and CLI evidence** — Terraform configuration summary plus screenshots of at least three CLI operations across Compute and Storage (section 7.5–7.7).
4. **Persistence and recovery test** — uploaded file, `/data` mount, post-upload snapshot, recovered disk comparison result.
5. **Security and RBAC** — NSG rules, storage firewall settings, blob container private access, SAS expiry/permissions, role assignments with scopes.
6. **AWS vs Azure comparison and cost/limitations** — condensed section 11 table, actual short-demo spend vs estimate, cleanup confirmation.

Suggested screenshots: (1) `terraform output` with subscription IDs redacted; (2) CloudVault UI/health + upload/download; (3) NSG rule table; (4) `findmnt /data` and container mount; (5) snapshot created + recovered disk attached/read-only compare; (6) blob upload/list and SAS download result (mask SAS token); (7) storage security settings; (8) RBAC role assignments.

Suggested 5–8 minute demo video flow:

- **0:00–1:00** — architecture, region/VM choice, Terraform files and no-secret handling.
- **1:00–2:30** — deployed VM/NSG output, restricted ingress, CloudVault upload/download/health.
- **2:30–4:00** — `/data` on managed disk, create snapshot, restore disk and read-only verify recovery.
- **4:00–5:30** — Storage upload/download with Entra ID and short-lived SAS; show permissions/expiry (mask token).
- **5:30–6:30** — RBAC assignments and least-privilege scope; storage firewall settings.
- **6:30–7:30** — AWS vs Azure differences, cost estimate, cleanup and lessons learned.

## 13. Items requiring explicit approval before deployment

1. Registering `Microsoft.Compute`, `Microsoft.Network`, and `Microsoft.Storage` resource providers in the Azure for Students subscription.
2. Creating billable resources in `denmarkeast` using the current subscription: one `Standard_B1ms` VM, two managed disks, one static public IP, snapshots, one StorageV2 account, and blob storage.
3. Accepting the cost estimate/uncertainty (especially the unconfirmed Denmark East B1ms price and quota) and using Azure for Students credit.
4. Confirming `denmarkeast` region and `Standard_B1ms` VM size (or approving an alternative allowed region/SKU if quota requires it).
5. Providing/approving the SSH public key, the admin workstation `/32` for `ssh_allowed_cidr` and `app_allowed_cidr`, and the subscription selection via environment variables.
6. Assigning `Storage Blob Data Contributor` to the deploying principal on the storage account and to the VM's system-assigned identity on the blob container only; accepting that the existing subscription Owner assignment remains broader than least privilege.
7. Disabling Storage account Shared Key access and public blob access, and using selected-network firewall rules (admin IPs + VM public IP + public subnet service endpoint) instead of a private endpoint/VPN; accepting the public-network-enabled-with-deny design.
8. Allowing VM outbound internet during cloud-init/image build for Docker apt repository and Docker Hub/image pulls.
9. Creating the Terraform baseline snapshot plus CLI on-demand snapshot and recovered managed disk during the demo (extra snapshot/recovered-disk charges).
10. Running the destructive cleanup: deleting CLI-created snapshot/recovered disk, running `terraform destroy`, and deleting all CloudVault data.
11. Accepting the demo security posture: CloudVault has no authentication and is served over HTTP; only the admin `/32` may reach port 8080, and no feature beyond the assignment will be added.
12. Keeping Terraform state locally (git-ignored) for this single-operator coursework deployment, or approving a separate remote backend design if state sharing is required.
