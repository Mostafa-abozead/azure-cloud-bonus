# Azure CloudVault — Evidence Index

**Project:** CSE363 Azure Bonus — CloudVault  
**Audit date:** 2026-12-17 (UTC)  
**Audit scope:** Read-only inspection of the deployed Azure resources and existing project evidence. No Azure resources, network/NSG rules, storage settings, RBAC assignments, application files, or Terraform infrastructure were created, updated, or deleted during this audit.

All screenshots and CLI records below are sanitized: public IP addresses, subscription IDs, tenant IDs, SSH keys, SAS tokens, credentials, and secret signatures are omitted or redacted.

## 1. Screenshot Inventory

All screenshots are stored in `screenshots/`.

| Screenshot | Requirement / Evidence Demonstrated | Status |
| --- | --- | --- |
| `screenshots/azure-vm-running.png` | Azure Linux VM `cloudvault-vm` is `VM running` in `denmarkeast`; `Standard_B1ms`; Ubuntu 24.04 LTS (`Canonical / ubuntu-24_04-lts / server / 24.04.202612110`); SystemAssigned managed identity | New in this audit |
| `screenshots/azure-vnet-subnets-nsg.png` | VNet `cloudvault-vnet` (`10.20.0.0/16`) with public `10.20.1.0/24` and private `10.20.2.0/24` subnets; associated NSGs; public NSG allows SSH 22 and app 8080 only from redacted `<admin-source>/32`; explicit deny-all at priority 4096; private NSG denies Internet inbound; no `0.0.0.0/0` allow rule | New in this audit |
| `screenshots/cloudvault-browser.png` | CloudVault web UI rendered in a browser with stored file `cv-demo.txt` listed; browser accessed through a read-only local SSH tunnel so the Azure public IP is not exposed in the screenshot | New in this audit |
| `screenshots/azure-managed-disk-persistence.png` | 32 GiB `StandardSSD_LRS` managed disk `cloudvault-data` attached to the VM at LUN 10; `/dev/disk/azure/scsi1/lun10 -> /dev/sdc`; `/data` mounted ext4; fstab UUID entry with `nofail`; UID/GID `10001`, mode `750`; persisted `/data/cv-demo.txt`; container bind mount `/data -> /data`; container `running/healthy` | New in this audit |
| `screenshots/azure-snapshot-recovery-verification.png` | Snapshot `cloudvault-data-snap-20261217181020` `Succeeded` (32 GiB `Standard_LRS`); restored disk `cloudvault-data-recovered` (32 GiB `StandardSSD_LRS`) attached at LUN 11; recovered device identified via Azure LUN (`/dev/sdd`); mounted read-only (`ro,relatime,norecovery`); recovered `/data/cv-demo.txt` exists, 43 bytes, SHA256 matches original, `cmp` identical; restored filesystem unmounted; original disk remained at LUN 10 | New in this audit |
| `screenshots/azure-blob-private-container.png` | Storage account `cloudvaultgcm1u3` and private container `cloudvault-blobs` (`publicAccess: null`); blob `cv-demo.txt` 43 bytes `BlockBlob`; shared key disabled, public blob access disabled, firewall default Deny, TLS 1.2, HTTPS only | Existing, retained |
| `screenshots/azure-blob-upload-download.png` | Entra ID upload (`--auth-mode login`, no account keys), blob list showing `cv-demo.txt` 43 bytes, Entra ID download, SHA256 match and `cmp` identical | Existing, retained |
| `screenshots/azure-blob-sas-verification.png` | Short-lived read-only user-delegation SAS (HTTPS only, expiry `2026-12-17T18:33Z`, `--permissions r`, `--as-user`, `--auth-mode login`); non-secret SAS parameters; SAS download HTTP 200, 43 bytes, SHA256 match; SAS token/signature redacted | Existing, retained |
| `screenshots/azure-rbac-least-privilege.png` | Deploying principal has `Storage Blob Data Contributor` scoped to storage account `cloudvaultgcm1u3`; VM system-assigned managed identity has `Storage Blob Data Contributor` scoped only to container `cloudvault-blobs`; storage shared key disabled; subscription and principal IDs redacted | New in this audit |

## 2. Requirement-to-Evidence Map

| Assignment Requirement | Screenshot Evidence | CLI / Supporting Evidence |
| --- | --- | --- |
| 1. Azure Linux VM running CloudVault Docker application | `screenshots/azure-vm-running.png`; `screenshots/cloudvault-browser.png`; `screenshots/azure-managed-disk-persistence.png` | `az vm show -d -g cloudvault-rg -n cloudvault-vm` shows `VM running`, `Standard_B1ms`, Ubuntu 24.04 LTS, `denmarkeast`. VM `docker inspect` shows container `running` / `healthy`, and the UI is reachable via a local SSH tunnel. |
| 2. VNet with public/private subnets, NSGs, restricted admin access, AWS comparison | `screenshots/azure-vnet-subnets-nsg.png` | `az network vnet subnet list` shows `cloudvault-public-subnet` `10.20.1.0/24` and `cloudvault-private-subnet` `10.20.2.0/24`; `az network nsg rule list` shows SSH 22 and 8080 allowed only from redacted `<admin-source>/32`, with explicit deny-all and no `0.0.0.0/0` allow rule. AWS comparison is documented in `infra/azure/README.md` Section 11. |
| 3. Managed Disk with persistent data, snapshot, and recovery | `screenshots/azure-managed-disk-persistence.png`; `screenshots/azure-snapshot-recovery-verification.png` | `az disk show` shows `cloudvault-data` attached, 32 GiB `StandardSSD_LRS` at LUN 10; VM terminal shows `/dev/sdc` mounted at `/data` with fstab UUID entry and persisted `cv-demo.txt`. `az snapshot show` shows snapshot `Succeeded`; `az disk show` and VM disk list show recovered disk attached at LUN 11; read-only mount + SHA256/cmp verification passed. |
| 4. Storage Account + Blob container upload/download + secure SAS | `screenshots/azure-blob-private-container.png`; `screenshots/azure-blob-upload-download.png`; `screenshots/azure-blob-sas-verification.png` | `az storage container show` / `az storage blob list` show private container and 43-byte blob; Entra ID upload/download with `--auth-mode login` passed with SHA256 match; `az storage blob generate-sas --permissions r --https-only --as-user --auth-mode login` produced a short-lived read-only HTTPS SAS whose download returned HTTP 200 and matched SHA256. Token redacted. |
| 5. RBAC with least privilege | `screenshots/azure-rbac-least-privilege.png` | `az role assignment list` shows `Storage Blob Data Contributor` for deploying principal at storage-account scope and for VM `ServicePrincipal` at container scope only. Shared key access is disabled. |
| 6. At least 3 Azure CLI operations across 2 Azure services | Evidence embedded in `screenshots/azure-vm-running.png`, `screenshots/azure-vnet-subnets-nsg.png`, `screenshots/azure-managed-disk-persistence.png`, `screenshots/azure-snapshot-recovery-verification.png`, `screenshots/azure-blob-private-container.png`, `screenshots/azure-blob-upload-download.png`, `screenshots/azure-blob-sas-verification.png`, `screenshots/azure-rbac-least-privilege.png` | Sanitized CLI operation record in Section 4 below covers Compute, Network, Storage, and Authorization operations across more than two Azure services. |
| 7. AWS vs Azure practical comparison | Not a screenshot requirement; documented comparison | `infra/azure/README.md` Section 11 maps VNet/VPC, NSG/SG, VM/EC2, Managed Disk/EBS, Snapshot/EBS Snapshot, Blob/S3, SAS/Presigned URL, Entra RBAC/IAM, managed identity/instance profile, CLI equivalents, and practical differences. |
| 8. Final report, diagram, screenshots, source, 5–8 minute demo video | Screenshot set in `screenshots/` plus architecture diagram and report/demo outline in `infra/azure/README.md` Sections 2 and 12 | Final narrative report and 5–8 minute demo video are separate submission deliverables and are not generated by this evidence-index task. |

## 3. Evidence Checklist

| Required Evidence | Status | Screenshot / Evidence |
| --- | --- | --- |
| Running Azure Linux VM with size/OS/region | PASS | `screenshots/azure-vm-running.png` |
| VNet with public and private subnets | PASS | `screenshots/azure-vnet-subnets-nsg.png` |
| NSG inbound rules and restricted admin/application access | PASS | `screenshots/azure-vnet-subnets-nsg.png` |
| CloudVault running and accessible in a browser | PASS | `screenshots/cloudvault-browser.png` |
| Managed disk attached and `/data` persistence | PASS | `screenshots/azure-managed-disk-persistence.png` |
| Snapshot and successful read-only recovery verification | PASS | `screenshots/azure-snapshot-recovery-verification.png` |
| Private Blob container and Entra ID upload/download | PASS | `screenshots/azure-blob-private-container.png`; `screenshots/azure-blob-upload-download.png` |
| Redacted user-delegation SAS verification | PASS | `screenshots/azure-blob-sas-verification.png` |
| Least-privilege RBAC assignments | PASS | `screenshots/azure-rbac-least-privilege.png` |

## 4. Sanitized Azure CLI Operations Record

At least three operations across at least two Azure services were executed/recorded successfully. No public IPs, subscription/tenant IDs, principal IDs, or tokens are included.

| Service | Command (sanitized) | Purpose | Successful Result |
| --- | --- | --- | --- |
| Compute | `az vm show -d -g cloudvault-rg -n cloudvault-vm --query "{name:name,location:location,powerState:powerState,size:hardwareProfile.vmSize,osType:storageProfile.osDisk.osType,imagePublisher:storageProfile.imageReference.publisher,imageOffer:storageProfile.imageReference.offer,imageSku:storageProfile.imageReference.sku,imageVersion:storageProfile.imageReference.version}" -o json` | Verify deployed VM state, size, OS image, and region | `cloudvault-vm` is `VM running`, `Standard_B1ms`, Linux, Canonical Ubuntu 24.04 LTS, `denmarkeast` |
| Network | `az network vnet subnet list -g cloudvault-rg --vnet-name cloudvault-vnet --query "[].{name:name,addressPrefix:addressPrefix,nsgId:networkSecurityGroup.id}" -o json` | Verify public/private subnet segmentation and NSG associations | Public `10.20.1.0/24` with `cloudvault-public-nsg`; private `10.20.2.0/24` with `cloudvault-private-nsg` |
| Network | `az network nsg rule list -g cloudvault-rg --nsg-name cloudvault-public-nsg --query "sort_by([].{priority:priority,name:name,access:access,protocol:protocol,source:sourceAddressPrefix,destinationPort:destinationPortRange}, &priority)" -o json` | Verify restricted inbound access and absence of open `0.0.0.0/0` allow rules | Priority 100: Allow TCP 22 from redacted `<admin-source>/32`; Priority 110: Allow TCP 8080 from redacted `<admin-source>/32`; Priority 4096: Deny all other inbound |
| Compute | `az disk show -g cloudvault-rg -n cloudvault-data --query "{name:name,location:location,diskSizeGB:diskSizeGB,sku:sku.name,diskState:diskState,managedByVM:contains(managedBy, 'virtualMachines/cloudvault-vm')}" -o json` | Verify managed data disk attachment and SKU | `cloudvault-data`, 32 GiB, `StandardSSD_LRS`, `Attached`, `managedByVM: true` |
| Compute | `az snapshot show -g cloudvault-rg -n cloudvault-data-snap-20261217181020 --query "{name:name,location:location,diskSizeGB:diskSizeGB,sku:sku.name,provisioningState:provisioningState,timeCreated:timeCreated}" -o json` | Verify snapshot was created successfully | Snapshot `Succeeded`, 32 GiB, `Standard_LRS`, `denmarkeast`, created `2026-12-17T18:10:28Z` |
| Compute | `az disk show -g cloudvault-rg -n cloudvault-data-recovered --query "{name:name,location:location,zones:zones,diskSizeGB:diskSizeGB,sku:sku.name,diskState:diskState,provisioningState:provisioningState}" -o json` and `az vm show ... --query "storageProfile.dataDisks[].{lun:lun,name:name,sizeGB:diskSizeGB,caching:caching}"` | Verify recovered disk properties and LUN 11 attachment | `cloudvault-data-recovered`, 32 GiB, `StandardSSD_LRS`, `Attached`, `Succeeded`; VM data disks show LUN 10 original and LUN 11 recovered |
| Storage | `az storage blob upload --account-name cloudvaultgcm1u3 --container-name cloudvault-blobs --name cv-demo.txt --file ./cv-demo.txt --auth-mode login --no-progress --only-show-errors` | Upload CloudVault test file using Entra ID authentication, no account key | Command exited 0; blob visible in subsequent list and download |
| Storage | `az storage blob list --account-name cloudvaultgcm1u3 --container-name cloudvault-blobs --auth-mode login --query "[].{name:name,size:properties.contentLength,contentType:properties.contentSettings.contentType,blobType:properties.blobType}" -o json` | List blob and verify name, size, type | `cv-demo.txt`, 43 bytes, `BlockBlob`, `text/plain` |
| Storage | `az storage blob download --account-name cloudvaultgcm1u3 --container-name cloudvault-blobs --name cv-demo.txt --file ./download-cli/cv-demo.txt --auth-mode login --no-progress --only-show-errors` plus `sha256sum` / `cmp` | Download with Entra ID and verify integrity | 43 bytes downloaded; SHA256 `a1fa4e11818950a59165077cac0be324de0377ff7e66ef3ee0e62944ccc63c52` matched; `cmp` identical |
| Storage | `az storage blob generate-sas --account-name cloudvaultgcm1u3 --container-name cloudvault-blobs --name cv-demo.txt --permissions r --expiry "$EXPIRY" --https-only --as-user --auth-mode login --full-uri -o tsv` | Generate short-lived read-only HTTPS user-delegation SAS | SAS generated with `sp=r`, `spr=https`, expiry `2026-12-17T18:33Z`; token redacted; SAS URL download returned HTTP 200, 43 bytes, SHA256 match |
| Authorization | `az role assignment list --scope "$STORAGE_ACCOUNT_ID" --query "[].{role:roleDefinitionName,principalType:principalType,scope:scope}" -o json` and `az role assignment list --assignee "$VM_IDENTITY_PRINCIPAL_ID" --all --query "[].{role:roleDefinitionName,principalType:principalType,scope:scope}" -o json` | Verify least-privilege Storage RBAC scopes | Deploying User has `Storage Blob Data Contributor` at account scope; VM ServicePrincipal has same role scoped to `cloudvault-blobs` container only |

## 5. Safety and Non-Repetition Notes

- Snapshot, restore, blob upload, blob download, and SAS download operations were **not repeated** during this audit because they had already passed in prior tasks. Existing screenshots were retained and current read-only Azure state was verified.
- The audit used read-only Azure CLI `show`/`list`/`role assignment list` queries and read-only SSH inspection commands only.
- The CloudVault browser screenshot was captured through a temporary local SSH port-forward to the VM; it did not modify Azure infrastructure, NSG rules, storage, disks, or application source.
- No Azure resource was created, updated, or deleted. The only files added were sanitized screenshots under `screenshots/` and this evidence index.
