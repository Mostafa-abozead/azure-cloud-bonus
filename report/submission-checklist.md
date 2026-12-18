# Azure CloudVault Bonus — Final Submission Checklist

**Project:** CloudVault — CSE363 Azure Bonus  
**Deployment region:** Azure Denmark East (`denmarkeast`)  
**Verification dates:** 2026-12-17 (deployment/audit, UTC); 2026-12-18 (QA/remediation, UTC)  
**Final report:** [report/azure-cloud-bonus-report.md](azure-cloud-bonus-report.md)  
**Evidence index:** [report/evidence-index.md](evidence-index.md)  
**Project status:** [PROJECT_STATUS.md](../PROJECT_STATUS.md)  
**Demo run sheet:** [DEMO_RUN_SHEET.md](../demo/DEMO_RUN_SHEET.md)

> Statuses use only the allowed set: **PASS**, **FIXED**, **FAIL**, **BLOCKED**, **NOT VERIFIED**.

## 1. Azure Bonus Requirement Matrix

| # | Azure Bonus Requirement | Report Section | Screenshot / CLI Evidence | Status | Remaining Limitation / Note |
| --- | --- | --- | --- | --- | --- |
| 1 | Create and run an Azure Linux VM and deploy CloudVault Docker application, accessible in a browser | §2, §4 | `screenshots/azure-vm-running.png`; `screenshots/cloudvault-browser.png`; `screenshots/cloudvault-browser-external-2026-12-18.png`; CLI `az vm show -d`; VM `docker inspect`, `docker compose ps`, `/health` | **PASS** | Application has no authentication and uses HTTP on port 8080; access is restricted by NSG admin `/32`. External access broken by stale admin IP was repaired during QA. |
| 2 | Create an Azure VNet with public and private subnets and NSGs that restrict SSH/application access to the admin source | §3 | `screenshots/azure-vnet-subnets-nsg.png`; CLI `az network vnet subnet list`; `az network nsg rule list`; `az network nic list-effective-nsg` | **PASS** | Admin `/32` rotated 2026-12-18 (**FIXED**). No `0.0.0.0/0` allow rule. Private subnet is reserved with no workload to avoid extra cost. No Bastion/VPN/private endpoint. |
| 3 | Attach a Managed Disk, persist application data at `/data`, create a snapshot, and verify recovery | §5 | `screenshots/azure-managed-disk-persistence.png`; `screenshots/azure-snapshot-recovery-verification.png`; CLI `az disk show`, `az snapshot show`, `az disk create`, `az vm disk attach`; VM `findmnt`, fstab, SHA256/`cmp` | **PASS** | Recovery verified read-only. Recovered disk left attached after the drill caused a duplicate-UUID mount ambiguity after reboot; detached (preserved `Unattached`) and original LUN 10 remounted (**FIXED**). CLI snapshot and detached recovered disk remain allocated; clean up separately with explicit approval if tearing down. VM is single, unzoned. |
| 4 | Create a Storage Account and private Blob container; upload/download with Entra ID; generate and test a short-lived secure user-delegation SAS | §6 | `screenshots/azure-blob-private-container.png`; `screenshots/azure-blob-upload-download.png`; `screenshots/azure-blob-sas-verification.png`; CLI `az storage blob upload/list/download/generate-sas` with `--auth-mode login` and `--as-user` | **PASS** | Storage uses `publicNetworkAccess: Enabled` with default-Deny firewall and selected networks, not private-endpoint-only. Storage firewall admin IP rotated 2026-12-18 (**FIXED**). SAS token redacted and removed after testing. |
| 5 | Configure least-privilege RBAC for storage access | §7 | `screenshots/azure-rbac-least-privilege.png`; CLI `az role assignment list` at storage-account scope and for VM managed identity | **PASS** | Deployer has account-scoped `Storage Blob Data Contributor`; VM identity is container-scoped. The deploying user's pre-existing subscription `Owner` assignment remains broader than least privilege and was not changed. |
| 6 | Perform at least three Azure CLI operations across at least two Azure services | §8; `report/evidence-index.md` §4, §6 | Sanitized commands in report/evidence index covering Compute, Network, Storage, Authorization, and Terraform; evidence embedded in screenshots above | **PASS** | More than three operations across four Azure service areas plus Terraform are recorded. Public IPs, subscription/tenant IDs, principal IDs, and SAS tokens are redacted. |
| 7 | Provide a practical AWS vs Azure comparison | §9; references | Report comparison table covering compute, networking/security, storage, IAM, pricing/resource management, deployment/administration | **PASS** | Comparison is qualitative and documentation-based; no head-to-head performance or price benchmark was run. |
| 8 | Provide final technical report, architecture diagram, evidence screenshots, and source/configuration | Entire report; §2.1 diagram; §10; `PROJECT_STATUS.md` | `report/azure-cloud-bonus-report.md` (MD/PDF); `report/evidence-index.md`; `report/submission-checklist.md`; `PROJECT_STATUS.md`; 10 screenshots; source, Dockerfile, Compose, tests, `infra/azure/` | **PASS** | Report references the screenshots; PDF regenerated from updated markdown. |
| 9 | Demo video (5–8 minutes, silent walkthrough) | `demo/DEMO_RUN_SHEET.md`; report §10.4 | Existing clip `demo/2026-12-17 21-16-04.mkv` is 166.7 s (2:47), below required length | **BLOCKED** | Agent cannot record a compliant human walkthrough; no video was fabricated. Record a new 5–8 minute silent demo using `demo/DEMO_RUN_SHEET.md`. Keep the short clip or replace it only after recording a compliant one. |

## 2. Screenshot Evidence Checklist

Ten verified, sanitized PNG screenshots are present in `screenshots/` and are referenced in the report/evidence index.

| Screenshot | Demonstrates | Report Reference | Status |
| --- | --- | --- | --- |
| `screenshots/azure-vm-running.png` | Azure Linux VM `cloudvault-vm`, `VM running`, `Standard_B1ms`, Ubuntu 24.04 LTS, `denmarkeast` | §2.2 | **PASS** |
| `screenshots/azure-vnet-subnets-nsg.png` | VNet `10.20.0.0/16`, public/private `/24` subnets, NSG rules with admin-restricted SSH/8080 and deny-all | §3 | **PASS** |
| `screenshots/cloudvault-browser.png` | CloudVault UI in browser with stored `cv-demo.txt`; local tunnel avoids public-IP display | §1, §4 | **PASS** |
| `screenshots/cloudvault-browser-external-2026-12-18.png` | Direct external headless-Chrome render of CloudVault through the Azure public IP on 8080 during 2026-12-18 QA | §4, §10.5 | **PASS** |
| `screenshots/azure-managed-disk-persistence.png` | 32 GiB Managed Disk at LUN 10, `/data` ext4 mount, fstab UUID, persisted file, `/data` bind mount, healthy container | §4, §5 | **PASS** |
| `screenshots/azure-snapshot-recovery-verification.png` | Snapshot `Succeeded`, restored disk at LUN 11 during drill, read-only mount, matching SHA256 and `cmp` | §5 | **PASS** |
| `screenshots/azure-blob-private-container.png` | Private container `cloudvault-blobs` (`publicAccess: null`), blob listing, storage security settings | §6 | **PASS** |
| `screenshots/azure-blob-upload-download.png` | Entra ID upload/list/download and SHA256 match without account keys | §6.1 | **PASS** |
| `screenshots/azure-blob-sas-verification.png` | Read-only HTTPS user-delegation SAS with short expiry, HTTP 200 download, SHA256 match, token redacted | §6.2 | **PASS** |
| `screenshots/azure-rbac-least-privilege.png` | Account-scoped deployer role and container-scoped VM managed identity role with IDs redacted | §7 | **PASS** |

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
- [x] QA remediation log and current verification results (§10.5)
- [x] Measured results, configuration facts, estimates, and general comparisons clearly distinguished
- [x] Official Microsoft Azure and AWS references with working URLs (References)
- [x] Screenshots integrated by filename in the report and evidence index

## 4. Submission File Checklist

- [x] `report/azure-cloud-bonus-report.md` — complete technical report
- [x] `report/azure-cloud-bonus-report.pdf` — regenerated PDF matching the updated report
- [x] `report/evidence-index.md` — screenshot inventory, requirement mapping, CLI operations record, QA addendum
- [x] `report/submission-checklist.md` — this file
- [x] `PROJECT_STATUS.md` — completion matrix, fixes, test results, limitations, manual tasks
- [x] `demo/DEMO_RUN_SHEET.md` — exact 5–8 minute silent demo run sheet and recording instructions
- [x] `screenshots/` — 10 verified, sanitized PNG screenshots
- [x] `infra/azure/` — Terraform configuration, cloud-init, Compose override, deployment README
- [x] `app.py`, `templates/index.html`, `Dockerfile`, `requirements.txt`, `compose.yaml` — CloudVault source and Docker configuration
- [x] `tests/test_app.py` — 13 unit tests (all passing)
- [x] Architecture diagram included in report and infrastructure README
- [x] CLI commands and explanations in report, evidence index, and README
- [x] Test results recorded in `PROJECT_STATUS.md`, report §10.5, and evidence index §6
- [ ] Final 5–8 minute silent demo video — **BLOCKED** (manual recording required; existing 2:47 clip is below requirement)

**Do not submit:** `infra/azure/terraform.tfstate`, `terraform.tfstate.backup`, `.terraform/`, any plan files, `terraform.tfvars`, temporary credentials, or SAS files. Local Terraform state contains resource metadata and is git-ignored. Never include private SSH keys.

## 5. Outstanding Limitations and Follow-up Items

1. **Demo video — BLOCKED (manual):** No compliant 5–8 minute final recording exists. The existing `demo/2026-12-17 21-16-04.mkv` is 166.7 seconds (2:47). Follow `demo/DEMO_RUN_SHEET.md`, record a silent 5–8 minute walkthrough, and verify duration before submitting. Do not fabricate or claim a longer video.
2. **Cleanup — pending approval:** The deployed Azure resources, CLI-created snapshot `cloudvault-data-snap-20261217181020`, and recovered disk `cloudvault-data-recovered` (currently `Unattached`) remain allocated for assessment. Delete the CLI snapshot/recovered disk separately only with explicit approval before `terraform destroy`.
3. **Billing measurement — NOT VERIFIED:** Cost figures are estimates from the Azure Retail Prices API and are not an invoice. The Denmark East `Standard_B1ms` price was unavailable and was proxied from nearby allowed regions. The detached retained recovered disk is outside the monthly total.
4. **Application/network security:** CloudVault has no application authentication and uses HTTP on port 8080. Access relies on the NSG admin `/32` restriction. No TLS reverse proxy, WAF, Bastion, VPN, or private endpoint is deployed.
5. **Storage network mode:** `publicNetworkAccess` is `Enabled` with firewall `Deny` and selected admin/VM/service-endpoint rules; the design is not private-endpoint-only.
6. **RBAC:** The deploying user's pre-existing subscription-scope `Owner` assignment is broader than least privilege. The VM managed identity is scoped only to the container.
7. **Admin IP rotation:** The administrator `/32` changed on 2026-12-18 and was updated in place in both NSG rules and storage firewall. Any future admin IP change requires the same update; never widen to `0.0.0.0/0`.
8. **Availability:** The VM is a single unzoned instance without availability-zone redundancy or autoscaling.

## 6. Final Safety Confirmation

- No Azure resource, snapshot, recovered disk, or `/data` file was deleted during deployment, QA, or documentation work.
- No VM was recreated; no original Managed Disk was detached or formatted; no new paid Azure resource was created.
- The original data disk remains attached at LUN 10 with `/data` mounted from it; the recovered drill disk was detached (not deleted) to fix the duplicate-UUID mount conflict and remains preserved in `Unattached` state.
- NSG/firewall changes were limited to rotating the admin allow-list to the current administrator `/32`; all other restrictions and default Deny were preserved. SSH/8080 were never opened to `0.0.0.0/0`.
- Terraform state was refreshed only (`terraform apply -refresh-only`); final `terraform plan -detailed-exitcode` reported no changes, no replacements, no destroys.
- No secrets, tokens, SAS URLs, subscription IDs, tenant IDs, public IPs, private keys, or credentials are included in the report, checklist, evidence index, screenshots, or project status.
- No commit or push to GitHub was performed.
