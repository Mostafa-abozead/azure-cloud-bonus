# Azure CloudVault Bonus — Final Submission Checklist

**Project:** CloudVault — CSE363 Azure Bonus  
**Deployment region:** Azure Denmark East (`denmarkeast`)  
**Verification date:** 2026-12-17 (UTC)  
**Final report:** [report/azure-cloud-bonus-report.md](azure-cloud-bonus-report.md)  
**Evidence index:** [report/evidence-index.md](evidence-index.md)

## 1. Azure Bonus Requirement Matrix

| # | Azure Bonus Requirement | Report Section | Screenshot / CLI Evidence | Status | Remaining Limitation |
| --- | --- | --- | --- | --- | --- |
| 1 | Create and run an Azure Linux VM and deploy the existing CloudVault Docker application, accessible in a browser | §2 (Architecture and resource choices), §4 (Docker deployment and browser accessibility) | `screenshots/azure-vm-running.png`; `screenshots/cloudvault-browser.png`; `screenshots/azure-managed-disk-persistence.png`; CLI `az vm show -d`; VM `docker inspect`, `docker compose ps`, `/health` | **COMPLETE / PASS** | Application has no authentication and uses HTTP on port 8080; access is restricted by NSG source `/32`. |
| 2 | Create an Azure VNet with public and private subnets and NSGs that restrict SSH/application access to the admin source | §3 (VNet, subnets, NSGs, and network security) | `screenshots/azure-vnet-subnets-nsg.png`; CLI `az network vnet subnet list`; `az network nsg rule list` | **COMPLETE / PASS** | No `0.0.0.0/0` allow rule; admin source IP redacted. Private subnet is reserved with no workload to avoid extra cost. No Bastion/VPN/private endpoint. |
| 3 | Attach a Managed Disk, persist application data at `/data`, create a snapshot, and verify recovery | §5 (Managed Disk persistence, snapshot, and verified recovery) | `screenshots/azure-managed-disk-persistence.png`; `screenshots/azure-snapshot-recovery-verification.png`; CLI `az disk show`, `az snapshot show`, `az disk create`, `az vm disk attach`; VM `findmnt`, fstab, SHA256/`cmp` | **COMPLETE / PASS** | CLI-created snapshot and recovered disk are outside Terraform state and currently remain allocated; clean up separately if tearing down. VM is single, unzoned instance. |
| 4 | Create a Storage Account and private Blob container; upload/download with Entra ID; generate and test a short-lived secure user-delegation SAS | §6 (Storage Account, private Blob container, Entra ID, and user-delegation SAS) | `screenshots/azure-blob-private-container.png`; `screenshots/azure-blob-upload-download.png`; `screenshots/azure-blob-sas-verification.png`; CLI `az storage blob upload/list/download/generate-sas` with `--auth-mode login` and `--as-user` | **COMPLETE / PASS** | Storage uses `publicNetworkAccess: Enabled` with default-Deny firewall and selected networks, not a private-endpoint-only design. Token was redacted and removed after testing. |
| 5 | Configure least-privilege RBAC for storage access | §7 (RBAC and least-privilege access) | `screenshots/azure-rbac-least-privilege.png`; CLI `az role assignment list` at storage-account scope and for VM managed identity | **COMPLETE / PASS** | Deployer has account-scoped `Storage Blob Data Contributor`; VM identity is container-scoped. The deploying user's pre-existing subscription `Owner` assignment remains broader than least privilege and was not changed. |
| 6 | Perform at least three Azure CLI operations across at least two Azure services | §8 (Azure CLI operations); `report/evidence-index.md` §4 | Sanitized commands in report/evidence index covering Compute, Network, Storage, and Authorization; evidence embedded in screenshots above | **COMPLETE / PASS** | More than three operations across four service areas are recorded. Public IPs, subscription/tenant IDs, principal IDs, and SAS tokens are redacted. |
| 7 | Provide a practical AWS vs Azure comparison | §9 (Practical AWS vs Azure comparison); References | Report comparison table covering compute, networking/security, storage, IAM, pricing/resource management, and deployment/administration | **COMPLETE / PASS** | Comparison is qualitative and documentation-based; no head-to-head performance or price benchmark was run. |
| 8 | Provide final technical report, architecture diagram, evidence screenshots, and source/configuration | Entire report; §2.1 architecture diagram; §10 results/limitations | `report/azure-cloud-bonus-report.md`; `report/evidence-index.md`; `report/submission-checklist.md`; all 9 screenshots under `screenshots/`; source and `infra/azure/` configuration | **COMPLETE / PASS** | Report references all nine screenshots. Infrastructure and application files were not modified while preparing the report. |
| 9 | Demo video (5–8 minutes, if required by the course submission instructions) | Not included in written report; demo outline exists in `infra/azure/README.md` §12 | None | **NOT PRESENT / NOT CLAIMED** | No demo recording exists in the project. Record a 5–8 minute walkthrough if the course rubric requires video evidence. |

## 2. Screenshot Evidence Checklist

All nine verified screenshots are present in `screenshots/` and referenced in the report and evidence index.

| Screenshot | Demonstrates | Report Reference | Status |
| --- | --- | --- | --- |
| `screenshots/azure-vm-running.png` | Azure Linux VM `cloudvault-vm`, `VM running`, `Standard_B1ms`, Ubuntu 24.04 LTS, `denmarkeast` | §2.2 | Verified |
| `screenshots/azure-vnet-subnets-nsg.png` | VNet `10.20.0.0/16`, public/private `/24` subnets, NSG rules with admin-restricted SSH/8080 and deny-all | §3 | Verified |
| `screenshots/cloudvault-browser.png` | CloudVault UI in browser with stored `cv-demo.txt`; local tunnel avoids public-IP display | §1, §4 | Verified |
| `screenshots/azure-managed-disk-persistence.png` | 32 GiB Managed Disk at LUN 10, `/data` ext4 mount, fstab UUID, persisted file, `/data` bind mount, healthy container | §4, §5 | Verified |
| `screenshots/azure-snapshot-recovery-verification.png` | Snapshot `Succeeded`, restored disk at LUN 11, read-only mount, matching SHA256 and `cmp` | §5 | Verified |
| `screenshots/azure-blob-private-container.png` | Private container `cloudvault-blobs` (`publicAccess: null`), blob listing, storage security settings | §6 | Verified |
| `screenshots/azure-blob-upload-download.png` | Entra ID upload/list/download and SHA256 match without account keys | §6.1 | Verified |
| `screenshots/azure-blob-sas-verification.png` | Read-only HTTPS user-delegation SAS with short expiry, HTTP 200 download, SHA256 match, token redacted | §6.2 | Verified |
| `screenshots/azure-rbac-least-privilege.png` | Account-scoped deployer role and container-scoped VM managed identity role with IDs redacted | §7 | Verified |

## 3. Report Coverage Checklist

- [x] Project objective and CloudVault overview (§1)
- [x] Azure architecture and justified resource choices: VM size, Ubuntu version, region (§2)
- [x] Architecture diagram using deployed resources only (§2.1)
- [x] VNet, public/private subnets, NSGs, and network security (§3)
- [x] Docker deployment and browser accessibility (§4)
- [x] Managed Disk persistence, snapshot, and verified read-only recovery (§5)
- [x] Storage Account, private Blob container, Entra ID access, and user-delegation SAS (§6)
- [x] RBAC and least-privilege access (§7)
- [x] At least three meaningful Azure CLI operations across at least two services with purpose and outcome (§8)
- [x] Practical AWS vs Azure comparison covering compute, networking/security, storage, IAM, pricing/resource management, deployment/administration (§9)
- [x] Results, limitations, cost awareness, and conclusion (§10)
- [x] Measured results, configuration facts, estimates, and general comparisons clearly distinguished (evidence convention and inline labels)
- [x] Official Microsoft Azure and AWS references with working URLs (References)
- [x] All nine screenshots integrated by filename in the report and evidence index

## 4. Submission File Checklist

- [x] `report/azure-cloud-bonus-report.md` — complete 4–6 page technical report
- [x] `report/evidence-index.md` — screenshot inventory, requirement mapping, CLI operations record
- [x] `report/submission-checklist.md` — this file
- [x] `screenshots/` — 9 verified, sanitized PNG screenshots
- [x] `infra/azure/` — Terraform configuration, cloud-init, Compose override, deployment README
- [x] `app.py`, `templates/index.html`, `Dockerfile`, `requirements.txt`, `compose.yaml` — existing CloudVault source and Docker configuration present
- [ ] Demo video recording — not present; not claimed

**Do not submit:** `infra/azure/terraform.tfstate`, `terraform.tfstate.backup`, `.terraform/`, any plan files, or any temporary credentials/SAS files. Local Terraform state contains resource metadata and is git-ignored.

## 5. Outstanding Limitations and Follow-up Items

1. **Demo video:** No recording exists in the workspace. If the course rubric requires the 5–8 minute demonstration, record it using the outline in `infra/azure/README.md` §12. Do not claim a video is included.
2. **Cleanup:** The deployed Azure resources, CLI-created snapshot `cloudvault-data-snap-20261217181020`, and recovered disk `cloudvault-data-recovered` remain allocated for assessment. Delete the CLI snapshot/recovered disk separately before `terraform destroy` when cleanup is approved.
3. **Billing measurement:** Report cost figures are estimates from the Azure Retail Prices API and are not an actual invoice. The Denmark East `Standard_B1ms` price was unavailable and was proxied from nearby allowed regions. The retained recovered disk is outside the monthly total.
4. **Application/network security:** CloudVault has no application authentication and uses HTTP on port 8080. Access relies on the NSG admin `/32` restriction. No TLS reverse proxy, WAF, Bastion, VPN, or private endpoint is deployed.
5. **Storage network mode:** `publicNetworkAccess` is `Enabled` with firewall `Deny` and selected admin/VM/service-endpoint rules; the design is not private-endpoint-only.
6. **RBAC:** The deploying user's pre-existing subscription-scope `Owner` assignment is broader than least privilege. The VM managed identity is scoped only to the container.
7. **Availability:** The VM is a single unzoned instance without availability-zone redundancy or autoscaling.

## 6. Final Safety Confirmation

- No Azure resources were created, updated, or deleted during report preparation.
- No NSG, firewall, RBAC, storage, VM, disk, or network settings were changed.
- No application source files or Terraform infrastructure files were modified.
- No secrets, tokens, SAS URLs, subscription IDs, tenant IDs, public IPs, or credentials are included in the report, checklist, evidence index, or screenshots.
