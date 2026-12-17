# CloudVault on Microsoft Azure — CSE363 Azure Bonus Technical Report

**Project:** CloudVault — CSE363 Azure Cloud Computing Bonus  
**Deployed region:** Azure Denmark East (`denmarkeast`)  
**Deployment and verification date:** 2026-12-17 (UTC)  
**Evidence index:** [report/evidence-index.md](evidence-index.md)

> **Evidence convention.** This report distinguishes four kinds of statements: **Measured results** were observed in the deployed Azure subscription, on the VM, or through the browser and are recorded in the sanitized screenshots and `report/evidence-index.md`; **configuration facts** are defined by the Terraform, cloud-init, or Compose files and were confirmed during deployment where applicable; **estimates** are cost projections, not an invoice; and **general comparisons** summarize documented platform behavior from official Microsoft and AWS documentation. All identifiers and secrets are redacted.

## Executive Summary

CloudVault is an existing Flask file-storage application that stores uploaded files in `/data`. For the Azure bonus it was deployed unchanged to a Linux VM in Denmark East using Terraform under `infra/azure/` and the existing Dockerfile. The environment provides a VNet with public/private subnets and subnet-associated network security groups (NSGs), an Ubuntu 24.04 LTS `Standard_B1ms` VM running the CloudVault container, a 32 GiB Managed Disk mounted at `/data`, and a Storage account with a private Blob container.

Verification covered the full requirement set: VM and browser access, admin-restricted NSG ingress, Managed Disk persistence, snapshot restore with read-only SHA256 verification, Entra ID Blob upload/download, a short-lived read-only HTTPS user-delegation SAS, and least-privilege RBAC. Nine sanitized screenshots and the CLI evidence record are indexed in [report/evidence-index.md](evidence-index.md).

## 1. Project Objective and CloudVault Overview

The objective was to demonstrate practical Azure cloud deployment skills by migrating the existing CloudVault application onto Azure while preserving the application code. CloudVault is a minimal Flask web application in `app.py` with a single page (`templates/index.html`), an upload endpoint (`POST /upload`), a download endpoint (`GET /files/<name>`), and a health endpoint (`GET /health`). Uploaded files are stored as flat files under `DATA_DIR`, which defaults to `/data` (`app.py:19,65-70`). The application has no database and no application-level authentication; it is explicitly a coursework/demo service.

The application was kept unchanged. The Azure-specific changes were infrastructure and deployment configuration: Terraform under `infra/azure/` creates the Azure resources, `cloud-init.yaml.tftpl` prepares the VM and mounts the data disk, and `compose.azure.yaml` differs from the local Compose file by bind-mounting the VM's `/data` directory into the container instead of using a named Docker volume. The existing Dockerfile builds a Python 3.12 image, runs Gunicorn as UID/GID `10001` on port `8080`, and uses `/data` as the application data directory.

**Measured deployment result.** The CloudVault container was running and reported `healthy`, the VM-local `/health` check returned `{"status":"ok"}`, and the browser displayed the CloudVault UI with `cv-demo.txt` in the stored-files table. Evidence: [screenshots/cloudvault-browser.png](../screenshots/cloudvault-browser.png), [screenshots/azure-managed-disk-persistence.png](../screenshots/azure-managed-disk-persistence.png).

## 2. Azure Architecture and Resource Choices

### 2.1 Deployed architecture diagram

The diagram below reflects the deployed resources. Only resources that exist are shown. The private subnet is deployed and protected but intentionally contains no workload to avoid extra cost. CloudVault user uploads are stored on the Managed Disk at `/data`; the Blob container is a separate Azure Storage demonstration and is not used by the unchanged application code.

```mermaid
flowchart LR
    Admin["Admin workstation<br/>SSH + browser/HTTP<br/>admin /32 only"]

    subgraph RG["Azure Resource Group: cloudvault-rg — Denmark East"]
        subgraph VNET["VNet cloudvault-vnet — 10.20.0.0/16"]
            subgraph PUB["Public subnet cloudvault-public-subnet — 10.20.1.0/24<br/>NSG cloudvault-public-nsg: allow TCP 22 and 8080 from admin /32;<br/>deny all other inbound · Microsoft.Storage service endpoint"]
                PIP["Standard static public IP"] --> NIC["NIC"]
                NIC --> VM["Azure Linux VM cloudvault-vm<br/>Standard_B1ms · Ubuntu 24.04 LTS<br/>Docker + CloudVault (Gunicorn :8080)"]
                OS["OS disk 30 GiB<br/>StandardSSD_LRS"] --- VM
                DATA[("Managed Data Disk cloudvault-data<br/>LUN 10 · 32 GiB StandardSSD_LRS<br/>mounted at /data")] --- VM
                SNAP["Baseline snapshot<br/>cloudvault-data-baseline"] -. snapshot .-> DATA
            end

            subgraph PRIV["Private subnet cloudvault-private-subnet — 10.20.2.0/24<br/>NSG cloudvault-private-nsg: allow VirtualNetwork inbound;<br/>deny Internet and all other inbound · reserved, no workload"]
                RESERVED["Reserved address space"]
            end
        end

        ST["Storage Account cloudvaultgcm1u3<br/>StorageV2 · Standard LRS · Hot<br/>TLS 1.2+ · HTTPS only · Shared Key off<br/>public blob access off · firewall default Deny"]
        BLOB[("Private Blob container<br/>cloudvault-blobs")]
        MI["VM system-assigned managed identity"]
        DEP["Deployer/operator principal"]

        ST --- BLOB
    end

    Admin -->|"TCP 22 SSH / TCP 8080 HTTP"| PIP
    VM -->|"Microsoft.Storage service endpoint"| ST
    DEP -->|"Storage Blob Data Contributor<br/>storage-account scope<br/>Entra ID + user-delegation SAS"| ST
    MI -->|"Storage Blob Data Contributor<br/>container scope only"| BLOB
```

The original design diagram is in `infra/azure/README.md` Section 2. It was reviewed against the deployed resources; the diagram above adds the actual resource names and makes the NSG subnet boundaries and RBAC scopes explicit.

### 2.2 Justified resource choices

**Configuration facts and measured state:**

| Choice | Deployed value | Justification |
| --- | --- | --- |
| Region | `denmarkeast` | Subscription policy allowed only five regions (`switzerlandnorth`, `denmarkeast`, `norwayeast`, `uaenorth`, `belgiumcentral`). `Standard_B1ms` was listed only in Denmark East among those allowed regions. Denmark East was therefore both policy-compliant and compatible with the selected cheap VM size. |
| VM size | `Standard_B1ms` (1 vCPU, 2 GiB) [2] | The existing Docker image needs to build and run Python/Gunicorn; 1 GiB `B1s`/0.5 GiB `B1ls` would be tight. B1ms is a low-cost burstable general-purpose size with sufficient memory for the Docker build and Flask/Gunicorn service. The quota check reported limits of 6 regional vCPUs and 4 Standard BS-family vCPUs, sufficient for one 1-vCPU VM. |
| Operating system | Canonical Ubuntu 24.04 LTS (`Canonical / ubuntu-24_04-lts / server / 24.04.202612110`) | Long-term-support Linux image compatible with Docker Engine and the existing `python:3.12-slim` container workflow. The version was pinned for reproducibility. |
| VM identity | System-assigned managed identity | Provides an Azure-managed service principal for blob RBAC without storing credentials in the VM or application [14]. |
| OS disk | 30 GiB `StandardSSD_LRS` | Low-cost managed SSD for the OS and Docker images, separate from application data. |
| Data disk | `cloudvault-data`, 32 GiB `StandardSSD_LRS`, LUN 10, caching `None` | Dedicated persistent block storage for `/data`; the smallest Standard SSD tier; caching `None` avoids host-cache data-loss exposure for the data disk. |
| Networking | Standard static public IP on the NIC, VNet `cloudvault-vnet`, public/private `/24` subnets | Gives the admin a stable connection target while NSGs restrict the source. A separate private subnet demonstrates segmentation and is reserved for future private workloads. |
| Storage | `cloudvaultgcm1u3`, StorageV2, Standard LRS, Hot | Lowest-cost general-purpose storage configuration used for the small demo blob, with shared-key and anonymous public access disabled. |

**Measured VM result.** `az vm show -d` reported `powerState: VM running`, `size: Standard_B1ms`, `osType: Linux`, `location: denmarkeast`, and the expected Ubuntu image reference. Evidence: [screenshots/azure-vm-running.png](../screenshots/azure-vm-running.png).

## 3. Virtual Network, Subnets, NSGs, and Network Security

Azure Virtual Network provides isolated private networking, and subnets segment a VNet's address space [3][4]. The deployed VNet `cloudvault-vnet` uses `10.20.0.0/16`:

| Subnet | Prefix | Associated NSG | Deployed role |
| --- | --- | --- | --- |
| `cloudvault-public-subnet` | `10.20.1.0/24` | `cloudvault-public-nsg` | Hosts the VM NIC and has the `Microsoft.Storage` service endpoint. |
| `cloudvault-private-subnet` | `10.20.2.0/24` | `cloudvault-private-nsg` | Reserved segmented space; no paid workload deployed. |

**Configuration facts and measured NSG rules.** Azure NSGs are stateful packet filters that allow or deny traffic using prioritized rules [5]. The public NSG has three inbound rules: priority 100 allows TCP 22 (SSH) only from the admin source CIDR; priority 110 allows TCP 8080 (CloudVault HTTP) only from the admin source CIDR; and priority 4096 explicitly denies all other inbound traffic. The concrete admin public IP is redacted in all evidence; it is a single-host `/32`. Variable validation rejects `/0` for the SSH and application CIDRs. There is no allow rule from `0.0.0.0/0`, `*`, or `Internet` for SSH or port 8080.

The private NSG allows inbound traffic from `VirtualNetwork` at priority 100, explicitly denies `Internet` inbound at priority 110, and denies all other inbound traffic at priority 4096. Both NSGs are associated with their respective subnets. No Azure Bastion, VPN, NAT Gateway, or private endpoint was deployed.

**Measured verification.** `az network vnet subnet list` and `az network nsg rule list` confirmed the prefixes, NSG associations, admin-restricted allowances, and explicit deny rules. Evidence: [screenshots/azure-vnet-subnets-nsg.png](../screenshots/azure-vnet-subnets-nsg.png). The application and SSH access were successfully tested from the allowed admin source; the screenshots intentionally do not expose the public IP or the admin CIDR.

**Security limitation.** CloudVault itself has no authentication and is served over HTTP on port 8080, so the NSG source restriction is the compensating control. The design is suitable for a restricted coursework demonstration, not for untrusted public exposure.

## 4. Docker Deployment and Browser Accessibility

The VM's cloud-init bootstrap installed Docker Engine and the Docker Compose plugin, prepared the data disk, and configured the host. **Measured runtime versions:** Docker `29.10.2` and Docker Compose `v5.8.1`. The existing CloudVault files (`Dockerfile`, `requirements.txt`, `app.py`, and `templates/index.html`) were copied to the VM, and the existing Dockerfile was built into the local image `cloudvault:local` without application code changes.

`compose.azure.yaml` runs the `cloudvault` service with:

- port `8080:8080`,
- the `/data:/data` bind mount so uploads land on the attached Managed Disk,
- the application's environment and 32 MB upload limit defaults,
- the existing health check, and
- `restart: unless-stopped` for recovery after VM reboot.

**Measured application results.** `docker inspect` reported the container as `running` and `healthy`; Docker Compose listed it as `Up ... (healthy)` and published port `8080`. The application health endpoint returned `{"status":"ok"}`. An earlier upload/download test returned HTTP `303`, and the downloaded file matched the uploaded content. The CloudVault page in the browser displayed the stored-files table with `cv-demo.txt` (43 bytes) and a download link. Evidence: [screenshots/cloudvault-browser.png](../screenshots/cloudvault-browser.png), [screenshots/azure-managed-disk-persistence.png](../screenshots/azure-managed-disk-persistence.png).

The browser evidence was captured through a temporary local SSH port-forward to the VM so that the browser screenshot would not reveal the Azure public IP. This was a local access method only and did not alter Azure resources or the application. The deployed public endpoint was also verified directly with HTTP health and upload/download checks during deployment.

## 5. Managed Disk Persistence, Snapshot, and Verified Recovery

Azure Managed Disks provide durable block storage managed by Azure independently of the VM's ephemeral lifecycle [6]. The deployed configuration uses:

- `cloudvault-data`: 32 GiB `StandardSSD_LRS`, attached to `cloudvault-vm` at LUN 10 with caching `None`;
- a Linux device identified through the Azure LUN symlink `/dev/disk/azure/scsi1/lun10 -> /dev/sdc`;
- an ext4 filesystem mounted at `/data` with identifier label `cloudvault-data`;
- an `/etc/fstab` entry `UUID=... /data ext4 defaults,nofail 0 2` to re-mount the disk after reboot;
- `/data` ownership UID/GID `10001:10001`, mode `0750`, matching the container user; and
- the Compose bind mount `/data -> /data`.

**Measured persistence result.** `/data/cv-demo.txt` existed on `/data` with size 43 bytes, mode `600`, and SHA256 `a1fa4e11818950a59165077cac0be324de0377ff7e66ef3ee0e62944ccc63c52`. The file was visible both on the mounted managed disk and inside the container's `/data` bind mount. Evidence: [screenshots/azure-managed-disk-persistence.png](../screenshots/azure-managed-disk-persistence.png).

### 5.1 Snapshot and recovery drill

**Measured results.** A post-upload snapshot of the attached data disk was created with Azure CLI:

- Snapshot: `cloudvault-data-snap-20261217181020`
- State: `Succeeded`
- Size/SKU/location: 32 GiB, `Standard_LRS`, `denmarkeast`
- Created: `2026-12-17T18:10:28.257801+00:00`

The snapshot was restored to a new 32 GiB `StandardSSD_LRS` managed disk, `cloudvault-data-recovered`. Because the VM was unzoned (`zones: null`), the restored disk was also created unzoned in the same region. The recovered disk was attached to `cloudvault-vm` at LUN 11 with caching `None`; the original disk remained attached at LUN 10.

Inside the VM, the recovered device was identified from its Azure LUN rather than assumed: `/dev/disk/azure/scsi1/lun11 -> /dev/sdd`, with udev path `acpi-MSFT1000:00-scsi-0:0:0:11`. The restored ext4 filesystem was mounted read-only with `mount -t ext4 -o ro,noload /dev/sdd /mnt/cloudvault-restore-verify`. `findmnt` reported `ro,relatime,norecovery`, ensuring no journal replay or writes to the restored disk.

The restored `/mnt/cloudvault-restore-verify/cv-demo.txt` existed, was 43 bytes, and had SHA256 `a1fa4e11818950a59165077cac0be324de0377ff7e66ef3ee0e62944ccc63c52`, identical to the original. `cmp -s` returned success (`CMP_IDENTICAL=yes`). The restored filesystem was unmounted after verification; the original disk was not detached or modified, the VM was not restarted, and CloudVault remained healthy. Evidence: [screenshots/azure-snapshot-recovery-verification.png](../screenshots/azure-snapshot-recovery-verification.png).

**Limitations and operational notes.** The Terraform-managed baseline snapshot `cloudvault-data-baseline` exists for baseline backup demonstration, while the recovery test used the separate post-upload CLI snapshot described above. CLI-created snapshots and the recovered disk are outside Terraform state and must be cleaned up separately if full teardown is performed. At the conclusion of the evidence audit, the recovered disk remained attached at LUN 11 (unmounted); this is harmless for the demo but represents an extra managed-disk cost until removed.

## 6. Storage Account, Private Blob Container, Entra ID Access, and User-Delegation SAS

Azure Blob Storage is Microsoft's object-storage service for unstructured data, and Storage accounts provide the namespace and security boundary [8][9]. The deployed account is:

- **Name:** `cloudvaultgcm1u3`
- **Kind/tier/replication:** `StorageV2`, Standard, LRS, Hot
- **Transport security:** minimum TLS `1.2`, HTTPS only
- **Access controls:** shared access key disabled (`allowSharedKeyAccess: false`); nested public blob access disabled (`allowBlobPublicAccess: false`)
- **Network access:** `publicNetworkAccess: Enabled` with firewall `defaultAction: Deny`; allowed paths are the admin workstation IP, the VM static public IP, and the public subnet through the `Microsoft.Storage` service endpoint. This is a selected-networks firewall design, not a private-endpoint-only design.

The container `cloudvault-blobs` was created with `container_access_type = private` using Entra ID authentication. Measured `az storage container show` returned `publicAccess: null` (private). Evidence: [screenshots/azure-blob-private-container.png](../screenshots/azure-blob-private-container.png).

### 6.1 Entra ID upload, listing, and download

**Measured results.**
1. The test file was checked on the VM at `/data/cv-demo.txt` (43 bytes, SHA256 `a1fa4e11...c63c52`).
2. Upload used `az storage blob upload ... --auth-mode login` with no account key.
3. `az storage blob list` returned `cv-demo.txt`, size 43 bytes, `BlockBlob`, content type `text/plain`, last modified `2026-12-17T18:18:08+00:00`.
4. `az storage blob download ... --auth-mode login` retrieved 43 bytes; SHA256 and `cmp` matched the original.

Evidence: [screenshots/azure-blob-upload-download.png](../screenshots/azure-blob-upload-download.png).

### 6.2 Short-lived user-delegation SAS

Azure Storage supports shared access signatures (SAS) for time-limited delegated access, and user-delegation SAS is secured with Microsoft Entra ID credentials rather than an account key [11][12]. For the download demonstration, a user-delegation SAS was generated with:

- `--permissions r` (read-only),
- `--https-only` (`spr=https`),
- `--as-user` and `--auth-mode login`,
- approximately 15-minute expiry: generated at `2026-12-17T18:18:31Z`, expiry `2026-12-17T18:33Z`.

**Measured result.** A download using the SAS URL returned HTTP `200` and 43 bytes, with SHA256 matching the original. The token was kept only in a protected temporary variable/file, never printed or saved to report output, and removed after the test. Evidence: [screenshots/azure-blob-sas-verification.png](../screenshots/azure-blob-sas-verification.png).

## 7. RBAC and Least-Privilege Access

Microsoft Entra ID controls identity, while Azure RBAC assigns roles at scopes such as subscription, resource group, storage account, or container [13][14]. The deployed blob data-plane permissions are:

| Principal | Role | Scope | Purpose |
| --- | --- | --- | --- |
| Deploying/operator User | `Storage Blob Data Contributor` | Storage account `cloudvaultgcm1u3` | Create the private container with Entra ID (shared key disabled), upload/download blobs for the demonstration, and generate user-delegation SAS tokens. |
| VM system-assigned managed identity (`ServicePrincipal`) | `Storage Blob Data Contributor` | Private container `cloudvault-blobs` only | Data-plane access limited to that single container; no storage account key and no broader account scope. |

`Storage Blob Data Contributor` includes the data-plane permissions needed for blob read/write and user-delegation key generation, so a separate `Storage Blob Delegator` role was not required for the deployer. Shared key access is disabled, so account-key authentication is not available. Evidence: [screenshots/azure-rbac-least-privilege.png](../screenshots/azure-rbac-least-privilege.png).

**Limitation.** The deploying user already held an existing subscription-scope `Owner` assignment before this project; that pre-existing assignment was not changed and remains broader than the new storage-scoped role. The VM identity itself has only the container-scoped role. RBAC propagation was handled during deployment with a 60-second wait before creating the container.

## 8. Azure CLI Operations

The assignment required at least three meaningful Azure CLI operations across at least two Azure services. The deployed workflow used Compute, Network, Storage, and Authorization operations. The table below summarizes sanitized commands and their purposes; full sanitized commands and outputs are in [report/evidence-index.md](evidence-index.md) Section 4.

| Service | Operation / command | Purpose | Successful measured outcome |
| --- | --- | --- | --- |
| Compute | `az vm show -d -g cloudvault-rg -n cloudvault-vm ...` | Verify VM state, size, OS image, and region | VM `VM running`, `Standard_B1ms`, Ubuntu 24.04 LTS, `denmarkeast`. |
| Network | `az network vnet subnet list -g cloudvault-rg --vnet-name cloudvault-vnet ...` | Verify public/private subnet prefixes and NSG associations | `10.20.1.0/24` public and `10.20.2.0/24` private, each with its NSG. |
| Network | `az network nsg rule list -g cloudvault-rg --nsg-name cloudvault-public-nsg ...` | Verify restricted admin access and deny-all posture | Allow TCP 22 and 8080 only from redacted admin `/32`; deny all other inbound; no `0.0.0.0/0` allow. |
| Compute | `az snapshot create` / `az snapshot show` | Create and verify a post-upload disk snapshot | `cloudvault-data-snap-20261217181020`, 32 GiB `Standard_LRS`, state `Succeeded`. |
| Compute | `az disk create` / `az vm disk attach` / `az disk show` | Restore snapshot to a new disk, attach at LUN 11, inspect status | `cloudvault-data-recovered`, 32 GiB `StandardSSD_LRS`, `Attached`, `Succeeded`. |
| Storage | `az storage blob upload --auth-mode login ...` | Upload test blob using Entra ID without an account key | Upload succeeded; blob listed and downloaded. |
| Storage | `az storage blob list` / `az storage blob download --auth-mode login ...` | List and retrieve the blob, then verify integrity | `cv-demo.txt`, 43 bytes, `BlockBlob`; SHA256 and `cmp` matched. |
| Storage | `az storage blob generate-sas --as-user --auth-mode login --permissions r --https-only ...` | Generate a short-lived read-only user-delegation SAS | HTTPS-only SAS with expiry `2026-12-17T18:33Z`; SAS download HTTP 200, SHA256 matched; token redacted. |
| Authorization | `az role assignment list --scope ...` and `--assignee <VM-principal> --all` | Verify least-privilege RBAC scopes | Account-scoped deployer role and container-scoped VM identity role confirmed. |

This exceeds the minimum of three operations across two services and spans four Azure service areas.

## 9. Practical AWS vs Azure Comparison

The comparison below is a **general platform comparison**, supplemented by practical observations from this deployment. It is not a performance or price benchmark.

| Concern | Microsoft Azure (this deployment) | Amazon Web Services equivalent | Practical comparison |
| --- | --- | --- | --- |
| Compute | `Standard_B1ms` Bv1-series Linux VM (1 vCPU, 2 GiB) [2]; Ubuntu image referenced by publisher/offer/SKU/version. | Amazon EC2 instance and AMI, with burstable T-family instances as the closest analog [17][18]. | Both provide low-cost burstable Linux VMs suitable for Docker demos. Azure size names and image references are declarative; EC2 AMI IDs are region-specific. Exact vCPU/RAM ratios and credit behavior differ, so compare specifications rather than names. |
| Networking and security | VNet with public/private subnets `10.20.1.0/24` and `10.20.2.0/24`; subnet-associated NSGs with allow and deny rules [3][4][5]. | Amazon VPC with public/private subnets; security groups (stateful, allow rules) and optional network ACLs [19][20]. | Concepts map closely. Azure NSGs support explicit deny rules and can be associated at subnet or NIC level; AWS security groups are allow-only and attached to network interfaces, while NACLs provide stateless subnet filtering. This project used an explicit Azure deny-all rule and a `/32` admin source. |
| Block storage and snapshots | Azure Managed Disks (`StandardSSD_LRS` OS/data disks) and snapshots; restored snapshot to a new Managed Disk [6][7]. | Amazon EBS volumes and EBS snapshots; restore to a new volume [21][22]. | Both decouple block storage from the VM lifecycle and support snapshot-based recovery. Azure's LUN/device mapping uses `/dev/disk/azure/scsi1/lunN`; both require careful device identification when attaching a recovered disk. |
| Object storage and delegated access | StorageV2 account with private Blob container, shared key disabled, selected-network firewall; Entra ID upload/download; user-delegation SAS [8][9][10][11][12]. | Amazon S3 with Block Public Access; presigned URLs for temporary object access [23][24]. | Both support private object storage, TLS, temporary HTTPS access, and avoiding long-term credentials. Azure's user-delegation SAS is signed with an Entra ID user delegation key and works with shared key disabled; S3 presigned URLs are generated from the credentials of an IAM principal. Azure selected-network firewall rules and AWS bucket/IAM policies are configured differently. |
| IAM and least privilege | Microsoft Entra ID + Azure RBAC; VM system-assigned managed identity with container-scoped `Storage Blob Data Contributor` [13][14]. | AWS IAM roles for EC2, delivered through instance profiles/metadata, with IAM policies [25]. | Both avoid embedding long-lived credentials in the VM. Azure separates control-plane role assignment from data-plane storage roles and can require RBAC propagation time; AWS policies are evaluated through IAM role permissions. |
| Pricing and resource management | Azure Retail Prices API and Pricing Calculator; resource group contains deployed resources; region policy restricts allowed locations [15][16]. | AWS Billing and Cost Management and AWS Pricing Calculator; resources managed by region/account and tags [26][27]. | Both are consumption-based. Persistent disks, snapshots, static public IPs, and stored objects can continue billing even when the VM is deallocated. Azure resource groups make grouped cleanup convenient; region availability, subscription policies, and quotas must be checked before deployment. Exact price comparison was not performed. |
| Deployment and administration | Terraform `azurerm` provider + Azure CLI + cloud-init; three resource providers required one-time registration in this student subscription; provider rejected `/32` storage IP rules until normalized. | Terraform AWS provider + AWS CLI + EC2 user data; IAM and region configuration are typical prerequisites. | Both support infrastructure-as-code and scripted bootstrap. Practical friction differs: Azure subscription policy/quota/provider registration and API validation details affected this deployment, while AWS requires configuring VPC/IAM/region resources and instance profiles. |

## 10. Results, Limitations, Cost Awareness, and Conclusion

### 10.1 Measured results

| Verification area | Result | Key measured evidence |
| --- | --- | --- |
| Azure Linux VM running | **PASS** | `VM running`, `Standard_B1ms`, Ubuntu 24.04 LTS, Denmark East. |
| VNet/subnets/NSG restriction | **PASS** | `/16` VNet, public/private `/24` subnets, admin-only TCP 22/8080, no `0.0.0.0/0` allow. |
| CloudVault Docker deployment | **PASS** | Container `running/healthy`, `/health` `{"status":"ok"}`, browser UI accessible. |
| CloudVault upload/download | **PASS** | HTTP `303` upload and matching downloaded content. |
| Managed Disk persistence | **PASS** | 32 GiB disk attached at LUN 10; `/data` ext4, fstab UUID, UID/GID `10001:10001`, bind mount, persisted file. |
| Snapshot creation | **PASS** | Snapshot `Succeeded`, 32 GiB `Standard_LRS`. |
| Restored disk creation/attachment | **PASS** | 32 GiB `StandardSSD_LRS` attached at LUN 11; identified via LUN symlink `/dev/sdd`. |
| Read-only recovery verification | **PASS** | Mounted `ro,relatime,norecovery`; SHA256 matched; `cmp` identical; original LUN 10 untouched. |
| Private Blob container | **PASS** | Container `publicAccess: null`; shared key/public blob access disabled; firewall default Deny. |
| Entra ID blob upload/list/download | **PASS** | `--auth-mode login`; `cv-demo.txt` 43 bytes; SHA256 matched. |
| User-delegation SAS generation/download | **PASS** | Read-only HTTPS SAS, expiry 2026-12-17T18:33Z; HTTP 200; SHA256 matched; token redacted. |
| RBAC least privilege | **PASS** | Deployer account-scoped; VM identity container-scoped `Storage Blob Data Contributor`. |
| Azure CLI operations across services | **PASS** | Compute, Network, Storage, Authorization operations recorded. |
| AWS vs Azure comparison | **PASS** | Covered in Section 9 with official references. |

### 10.2 Limitations and operational notes

- CloudVault has no application authentication and is served over plain HTTP on port 8080. Access is restricted by NSG source CIDR; no TLS reverse proxy, WAF, Bastion, VPN, or private endpoint was deployed.
- The storage account uses `publicNetworkAccess: Enabled` with a default-Deny firewall and selected admin IP, VM public IP, and service-endpoint subnet. It is not a private-endpoint-only architecture.
- The private subnet is deployed for segmentation demonstration but contains no workload.
- The deploying user retains a pre-existing subscription `Owner` assignment; only the new storage role and VM managed identity are within the project's least-privilege scope.
- The CLI-created snapshot and recovered disk are outside Terraform state. They remain deployed and must be deleted separately if the environment is torn down; keeping the recovered disk attached adds cost.
- The Terraform baseline snapshot is a separate baseline resource and was not used for the verified post-upload recovery test.
- The VM is a single unzoned instance; no availability-set/zone redundancy or autoscaling is implemented.
- Terraform state is local to the project and contains deployed resource metadata; it is git-ignored and must not be submitted or shared.
- Azure provider and quota steps are environment-specific: the three required resource providers were unregistered initially and `Standard_B1ms` quota was zero until verified after registration. The storage `ip_rules` API rejected `/32` CIDR syntax, so the configuration normalizes single-host rules to bare IPv4 addresses; re-plan showed only the remaining resources, zero changes/destroys, and apply completed.
- A demo video recording is not present in the project and no claim is made that one exists.

### 10.3 Cost awareness (estimates, not an invoice)

The recorded pre-deployment estimate used the Azure Retail Prices API for Denmark East, pay-as-you-go USD, excluding tax, credits, and data-transfer charges [15][16]. The Denmark East Retail API did not return a `Standard_B1ms` price row; nearby allowed-region B1ms Linux prices were used as a proxy (`$0.0264/hr` Norway East/Switzerland North and `$0.024/hr` West Europe).

| Cost item | Estimate basis | Approx. monthly if left running | Approx. 4-hour demo |
| --- | --- | --- | --- |
| `Standard_B1ms` VM | Proxy B1ms hourly range | `$17.52–$19.27` | `$0.10–$0.11` |
| Standard static public IP | `$0.005/hr` | `$3.65` | `$0.02` |
| OS + data Managed Disks | Two E4-tier Standard SSD LRS disks (`$2.74/month` each) | `$5.48` | `$0.03` |
| Baseline/on-demand snapshot | Empty/near-empty baseline; worst-case full-disk snapshot `$1.60–$4.64` | `~$0` baseline; up to `$4.64` | negligible for small file |
| Storage account + tiny blob | Hot LRS storage and transactions | `< $0.05` | `< $0.01` |
| Bandwidth | Tiny test transfers; not modelled | negligible | negligible |
| **Estimated total** | VM proxy range, near-empty baseline snapshot | **approx. `$26.65–$28.45/month`**; up to about `$33.09` with worst-case full-disk snapshot | **approx. `$0.15–$0.16`** |

These are estimates only; **actual billed spend was not measured**. The CLI-created recovery disk is not included in the total; if retained, it would add roughly another E4 disk charge (about `$2.74/month` by the same estimate, negligible prorated for a short drill). Azure for Students offer pricing/credits may differ. Deallocating the VM stops compute charges, but disks, static public IP, snapshots, and stored blobs continue to bill until deleted.

### 10.4 Conclusion

The Azure CloudVault bonus deployment met its functional and evidence objectives using the existing application unchanged. The design used a low-cost Denmark East `Standard_B1ms` VM, a segmented VNet with explicit NSG restrictions, a persistent Managed Disk with verified snapshot recovery, private Blob Storage with Entra ID and short-lived user-delegation SAS, and least-privilege container-scoped VM RBAC. The deployment and verification results are reproducible from the Terraform configuration, the sanitized CLI commands, and the nine screenshots catalogued in the evidence index. The main limitations are the demo-grade HTTP/no-authentication application exposure, selected-network rather than private-endpoint storage networking, unmeasured actual billing, and retained CLI-created recovery resources pending cleanup.

## References

Official documentation URLs were verified as reachable on 2026-12-17. Platform facts in the comparison and background sections are drawn from these sources; deployment measurements come from the project evidence.

1. Microsoft Learn — [Virtual machine sizes overview](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/overview)
2. Microsoft Learn — [Bv1 size series (including Standard_B1ms)](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/bv1-series)
3. Microsoft Learn — [What is Azure Virtual Network?](https://learn.microsoft.com/en-us/azure/virtual-network/virtual-networks-overview)
4. Microsoft Learn — [Add, change, or delete a subnet](https://learn.microsoft.com/en-us/azure/virtual-network/virtual-network-manage-subnet)
5. Microsoft Learn — [Azure network security groups overview](https://learn.microsoft.com/en-us/azure/virtual-network/network-security-groups-overview)
6. Microsoft Learn — [Overview of Azure Disk Storage](https://learn.microsoft.com/en-us/azure/virtual-machines/managed-disks-overview)
7. Microsoft Learn — [Create a snapshot of an Azure managed disk](https://learn.microsoft.com/en-us/azure/virtual-machines/snapshot-copy-managed-disk)
8. Microsoft Learn — [Storage account overview](https://learn.microsoft.com/en-us/azure/storage/common/storage-account-overview)
9. Microsoft Learn — [Introduction to Blob (object) Storage](https://learn.microsoft.com/en-us/azure/storage/blobs/storage-blobs-introduction)
10. Microsoft Learn — [Configure anonymous read access for containers and blobs](https://learn.microsoft.com/en-us/azure/storage/blobs/anonymous-read-access-configure)
11. Microsoft Learn — [Grant limited access to data with shared access signatures (SAS)](https://learn.microsoft.com/en-us/azure/storage/common/storage-sas-overview)
12. Microsoft Learn — [Use Azure CLI to create a user delegation SAS for a container or blob](https://learn.microsoft.com/en-us/azure/storage/blobs/storage-blob-user-delegation-sas-create-cli)
13. Microsoft Learn — [Azure built-in roles — Storage Blob Data Contributor](https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles#storage-blob-data-contributor)
14. Microsoft Learn — [Managed identities for Azure resources](https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/overview)
15. Microsoft Learn — [Azure Retail Prices REST API overview](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices)
16. Microsoft Azure — [Pricing Calculator](https://azure.microsoft.com/en-us/pricing/calculator/)
17. AWS Documentation — [Amazon EC2 instance types](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-types.html)
18. AWS Documentation — [Burstable performance instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances.html)
19. AWS Documentation — [Subnets for your VPC](https://docs.aws.amazon.com/vpc/latest/userguide/configure-subnets.html)
20. AWS Documentation — [Control traffic to your AWS resources using security groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html)
21. AWS Documentation — [Amazon EBS volumes](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-volumes.html)
22. AWS Documentation — [Amazon EBS snapshots](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-snapshots.html)
23. AWS Documentation — [Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)
24. AWS Documentation — [Download and upload objects with presigned URLs](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-presigned-url.html)
25. AWS Documentation — [IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)
26. AWS Documentation — [What is AWS Billing and Cost Management?](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/billing-what-is.html)
27. AWS — [AWS Pricing Calculator](https://calculator.aws/)
