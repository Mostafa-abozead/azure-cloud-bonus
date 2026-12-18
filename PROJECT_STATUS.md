# CloudVault Azure Bonus — Project Status

**Project:** CSE363 Azure Cloud Computing Bonus — CloudVault on Microsoft Azure  
**Deployment region:** Denmark East (`denmarkeast`)  
**Initial deployment/audit:** 2026-12-17 (UTC)  
**Post-deployment QA and remediation:** 2026-12-18 (UTC)  
**Overall status:** **PASS** for deployed infrastructure, live website, persistence, storage/RBAC, Terraform consistency, tests, and documentation; **BLOCKED** only on the manual 5–8 minute final demo video.

> Statuses in this document use only: **PASS**, **FIXED**, **FAIL**, **BLOCKED**, **NOT VERIFIED**.  
> Sensitive values (public IPs, admin IPs, subscription/tenant/principal IDs, SAS tokens, keys) are redacted throughout. Terraform state and `.terraform/` are local-only, git-ignored, and must not be submitted.

## 1. Current Azure State

| Resource / Item | Actual state | Status |
| --- | --- | --- |
| Resource group | `cloudvault-rg`, `denmarkeast` | **PASS** |
| Linux VM | `cloudvault-vm`, `Standard_B1ms`, Ubuntu `24.04.5 LTS` (kernel `7.0.0-1020-azure`), `VM running`, system-assigned managed identity | **PASS** |
| VNet / subnets | `cloudvault-vnet` `10.20.0.0/16`; `cloudvault-public-subnet` `10.20.1.0/24` (NSG `cloudvault-public-nsg`); `cloudvault-private-subnet` `10.20.2.0/24` (NSG `cloudvault-private-nsg`, no workload) | **PASS** |
| Public NSG inbound rules | Priority 100 Allow TCP 22 from current admin `/32` only; priority 110 Allow TCP 8080 from current admin `/32` only; priority 4096 Deny all other inbound; no `0.0.0.0/0` allow | **FIXED** (admin IP rotated 2026-12-18) / **PASS** |
| Public IP / NIC | Static Standard public IP `cloudvault-public-ip` on `cloudvault-nic`; address redacted in project documents | **PASS** |
| Managed data disk | `cloudvault-data`, 32 GiB `StandardSSD_LRS`, attached to `cloudvault-vm` at LUN 10, caching `None`; `/data` ext4 mounted from `/dev/disk/azure/scsi1/lun10 -> /dev/sda` | **PASS** |
| Data files | `/data/cv-demo.txt` 43 bytes, mode `600`, UID/GID `10001:10001`, SHA256 `a1fa4e11...c63c52` | **PASS** |
| Snapshots | Terraform baseline snapshot `cloudvault-data-baseline`; CLI on-demand snapshot `cloudvault-data-snap-20261217181020` (`Succeeded`, 32 GiB `Standard_LRS`); retained for evidence | **PASS** |
| Recovered disk | `cloudvault-data-recovered`, 32 GiB `StandardSSD_LRS`, `Succeeded`, **`Unattached`** (detached 2026-12-18, preserved not deleted) | **FIXED** duplicate-UUID mount conflict |
| Docker on VM | Docker `29.10.2`, Compose `v5.8.1`, services active/enabled, cloud-init done | **PASS** |
| CloudVault container | `cloudvault` running/healthy, restarts 0, image `cloudvault:local`, Gunicorn `27.0.1` with 2 workers and `--no-control-socket`, port 8080, `/data -> /data` bind mount | **PASS** / **FIXED** control socket |
| Storage account | `cloudvaultgcm1u3`, StorageV2, Standard LRS, Hot; shared key disabled; public blob access disabled; TLS 1.2; HTTPS only; firewall default Deny with VM public IP, current admin IP, and public-subnet service endpoint | **PASS** / **FIXED** admin IP rotation |
| Blob container / blob | `cloudvault-blobs` private (`publicAccess: null`); `cv-demo.txt` 43 bytes, matches `/data/cv-demo.txt` SHA256 | **PASS** |
| RBAC | Deployer: `Storage Blob Data Contributor` on storage account; VM managed identity: `Storage Blob Data Contributor` on container `cloudvault-blobs` only. Pre-existing subscription `Owner` for deployer remains (documented limitation) | **PASS** (with known limitation) |
| Terraform | `fmt -check` and `validate` pass; state refreshed with current admin `/32`; final `plan -detailed-exitcode` = no changes (exit 0) | **PASS** |
| Website through Azure public IP | `GET /health` HTTP 200 `{"status":"ok"}`; `GET /` HTTP 200; headless Chrome rendered page with `cv-demo.txt` from allowed admin source IP | **PASS** |

## 2. Deliverables Matrix

| Deliverable | Location | Status | Notes |
| --- | --- | --- | --- |
| Application source | `app.py`, `templates/index.html` | **PASS** | Unchanged; all functions verified live and by unit tests |
| Python dependencies | `requirements.txt` | **PASS** | Pinned Flask/Gunicorn; image builds and runs |
| Dockerfile | `Dockerfile` | **PASS** | Runs as UID/GID `10001`; `--no-control-socket` added and verified locally and on VM |
| Local Compose config | `compose.yaml` | **PASS** | `docker compose config -q` valid; isolated deployment healthy |
| Azure Compose config | `infra/azure/compose.azure.yaml` (synced as VM `~/cloudvault/compose.yaml`) | **PASS** | `/data:/data` bind mount, port 8080, health check |
| Terraform source | `infra/azure/main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `cloud-init.yaml.tftpl`, `compose.azure.yaml`, `terraform.tfvars.example` | **PASS** | Matches live infrastructure; safe plan; state excluded from submission |
| Unit tests | `tests/test_app.py` | **PASS** | 13 tests, all pass |
| Root README | `README.md` | **PASS** | Local + Azure overview, tests, security notes |
| Azure deployment README | `infra/azure/README.md` | **PASS** | Architecture, resource security, deployed runbook, verification, limitations |
| Technical report | `report/azure-cloud-bonus-report.md` and `.pdf` | **PASS** | Updated 2026-12-18; PDF regenerated from markdown |
| Architecture diagram | Report §2.1; `infra/azure/README.md` §2 | **PASS** | Reflects deployed resources |
| Evidence screenshot index | `report/evidence-index.md` | **PASS** | 10 screenshots, requirement map, CLI record, QA addendum |
| Evidence screenshots | `screenshots/` (10 PNGs) | **PASS** | Sanitized; includes direct external browser capture 2026-12-18 |
| Automated test results | `PROJECT_STATUS.md` §5; report §10.5; evidence index §6 | **PASS** | Actual commands/results recorded |
| CLI commands and explanations | Report §8; evidence index §4/§6; `infra/azure/README.md` | **PASS** | Compute, Network, Storage, Authorization, Terraform |
| Submission checklist | `report/submission-checklist.md` | **PASS** | Requirement matrix + limitations + safety confirmation |
| Silent 5–8 minute demo run sheet | `demo/DEMO_RUN_SHEET.md` | **PASS** | Exact timestamps, commands, redaction, recording/validation steps |
| Project status | `PROJECT_STATUS.md` | **PASS** | This file |
| Final 5–8 minute demo video | `demo/` | **BLOCKED** | Manual human recording required. Existing `demo/2026-12-17 21-16-04.mkv` is 166.7 s (2:47), below requirement; it is not claimed as final and was not modified. |

## 3. Problems Found, Root Causes, Fixes, and Verification

| # | Problem | Root cause | Fix | Verification | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | Website and SSH timed out from admin workstation despite running VM/healthy container | Admin public IP changed; NSG allow rules and storage firewall still contained old admin `/32` | Updated `AllowSshFromAdminCidr` and `AllowCloudVaultFromAdminCidr` in place to current admin `/32`; replaced storage firewall admin IP; preserved deny-all, VM IP, and subnet endpoint rules | External `/health` HTTP 200, root HTTP 200, browser render, SSH succeeded; effective NSG shows admin `/32` only + deny-all; blob Entra ID download succeeded | **FIXED** |
| 2 | After VM reboot, `/data` mounted recovered clone LUN 11 (`/dev/sdb`) instead of original LUN 10 (`/dev/sda`) | Restored snapshot clone shares the original ext4 filesystem UUID; attached clone matched fstab UUID | Stopped container, unmounted `/data`, detached `cloudvault-data-recovered` (resource preserved), mounted original LUN 10 disk, restarted container | VM data disks list only LUN 10; `findmnt /data` on LUN 10; `cv-demo.txt` intact; recovered disk `Unattached`; app healthy; external roundtrip passed | **FIXED** |
| 3 | Container logs: `Control server error: [Errno 13] Permission denied: '/home/cloudvault'` | Gunicorn 27 tries to create control socket in non-existent container user home | Added `--no-control-socket` to Dockerfile CMD; rebuilt local image and VM `cloudvault:local`; recreated container | Local Compose and VM logs free of control-socket error; Gunicorn 27.0.1 healthy with 2 workers | **FIXED** |
| 4 | Local Terraform state retained old admin `/32` after live CLI updates | `terraform plan` refresh does not persist refreshed attributes without applying | Ran `terraform apply -refresh-only -auto-approve` with updated `TF_VAR_ssh_allowed_cidr`/`TF_VAR_app_allowed_cidr` | State contains current `/32` in NSG/storage; final `terraform plan -detailed-exitcode` no changes (exit 0) | **FIXED** |
| 5 | Documentation claimed infrastructure undeployed/untested, recovered disk still attached, no test suite, no demo clip | Docs written before deployment/QA; evidence/status lagged actual state | Updated README, `infra/azure/README.md`, report, evidence index, checklist; created `PROJECT_STATUS.md`, `demo/DEMO_RUN_SHEET.md`, `tests/test_app.py`; regenerated PDF | Docs cross-checked against live state and outputs; no fabricated video/results | **FIXED** |
| 6 | Final 5–8 minute silent demo video missing | Recording requires a human-presenter screencast; only a 2:47 clip exists | Did not fabricate; documented exact run sheet with timestamps, commands, redaction, recording and validation instructions | Existing clip kept untouched; run sheet complete; human recording pending | **BLOCKED** (manual) |
| 7 | Actual billed Azure spend unknown | No invoice/cost-management query performed; Denmark East B1ms Retail API had no price row | Documented estimates only using nearby-region proxy rates; marked not measured | Estimates labeled clearly in report; no claim of actual spend | **NOT VERIFIED** |

## 4. QA Verification Commands and Recorded Results (2026-12-18)

| Check | Command (sanitized) | Observed result | Status |
| --- | --- | --- | --- |
| Unit tests | `/tmp/opencode/cv-venv/bin/python -W error::ResourceWarning -m unittest discover -s tests -v` (in project virtualenv) | `Ran 13 tests in 0.226s` / `OK` | **PASS** |
| Compose config | `docker compose config -q` | Exit 0, valid | **PASS** |
| Local image build and Compose smoke test | `docker compose -p cvqa up -d --build --wait`; curl health/upload/download; logs; `docker compose -p cvqa down -v` | Container healthy, `/health` `{"status":"ok"}`, upload 303, download matched, logs free of control-socket error | **PASS** |
| Dockerfile on VM | `scp` Dockerfile to `~/cloudvault`; `docker compose up -d --build --wait` via SSH | Image rebuilt, container `running/healthy`, restarts 0, Gunicorn 2 workers with `--no-control-socket`, logs clean | **PASS** |
| VM/container inspection | SSH: `. /etc/os-release`; `systemctl is-active/is-enabled docker`; `cloud-init status`; `docker inspect`; `docker top`; `ss -ltnp`; `findmnt /data`; `lsblk`; `ls -l /dev/disk/azure/scsi1/` | Ubuntu 24.04.5 LTS, Docker active/enabled, cloud-init done, container healthy, TCP 8080/22 listening, `/data` ext4 on `/dev/sda` via LUN 10 symlink | **PASS** |
| External HTTP health/root | `curl -fsS http://<azure-public-ip>:8080/health`; `curl -sS -o /dev/null -w '%{http_code}' http://<azure-public-ip>:8080/` | `/health` 200 `{"status":"ok"}`; root 200 | **PASS** |
| Browser render (external) | Headless Chrome screenshot and DOM dump against `http://<azure-public-ip>:8080/` from allowed admin `/32` | `<title>CloudVault</title>`, `<h1>CloudVault</h1>`, `Stored files (1)`, `cv-demo.txt`; PNG 1280x860 captured | **PASS** |
| External upload/download/persistence | Synthetic `cse363-qa-20261218.txt`: upload via curl multipart, download SHA256 compare, `docker compose restart`, re-download compare, remove synthetic file | Upload 303, download 200, SHA256 matched, persisted across restart, synthetic file cleaned up; `cv-demo.txt` preserved | **PASS** |
| Disk / recovered disk / snapshot | `az vm show` data disks; `az disk show` recovered; `az snapshot show` | VM disks show only `cloudvault-data` LUN 10; recovered `Unattached`, `Succeeded`; snapshot `Succeeded` | **PASS** |
| Effective NSG | `az network nic list-effective-nsg -g cloudvault-rg -n cloudvault-nic` | Allow TCP 22 admin `/32` priority 100; Allow TCP 8080 admin `/32` priority 110; Deny all priority 4096 | **PASS** |
| Blob privacy / Entra ID | `az storage container show`; `az storage blob download --auth-mode login`; `sha256sum`; `cmp` against `/data/cv-demo.txt` | `publicAccess: null`; 43-byte download SHA256 `a1fa4e11...c63c52` matched disk file | **PASS** |
| Terraform format/validate | `terraform fmt -check -recursive`; `terraform validate` | fmt clean; `Success! The configuration is valid.` | **PASS** |
| Terraform state refresh | `terraform apply -refresh-only -auto-approve` with updated CIDR env vars | 0 added, 0 changed, 0 destroyed remote objects; state updated | **PASS** |
| Terraform drift check | `terraform plan -detailed-exitcode -no-color` | `No changes. Your infrastructure matches the configuration.` exit 0 | **PASS** |
| Secret/state hygiene | `git status --short`; grep scan for subscription ID, public/admin IPs, principal IDs in docs; check ignored state files | No secrets in docs; `terraform.tfstate*`, `.terraform/`, `.terraform.lock.hcl` handling verified; no commit/push | **PASS** |

## 5. Known Limitations and Retained Resources

1. **Application security:** CloudVault has no authentication and runs HTTP on port 8080; access depends on NSG admin `/32` restriction. No TLS/reverse proxy/WAF/Bastion/VPN/private endpoint.
2. **Storage network mode:** `publicNetworkAccess: Enabled` with default-Deny firewall and selected networks (VM public IP, current admin IP, public-subnet service endpoint), not private-endpoint-only.
3. **Deployer over-privilege:** existing subscription-scope `Owner` assignment pre-dates the project and was not removed; project-created storage role is account-scoped and VM identity role is container-scoped.
4. **Retained recovery resources:** CLI snapshot `cloudvault-data-snap-20261217181020` and detached recovered disk `cloudvault-data-recovered` (`Unattached`) remain for evidence and incur storage cost until explicitly approved for deletion. They are outside Terraform state; delete separately before `terraform destroy` only with approval.
5. **Cost:** actual billed spend is **NOT VERIFIED**; all figures are estimates.
6. **Availability:** single unzoned VM, no redundancy/autoscaling.
7. **Admin IP rotation:** current admin `/32` is allow-listed in NSG and storage firewall; if admin IP changes, update both in place and re-run plan. Never use `0.0.0.0/0`.
8. **Terraform state:** local-only, git-ignored; contains resource metadata and must not be shared/submitted. No remote encrypted backend.
9. **Existing short demo clip:** `demo/2026-12-17 21-16-04.mkv` is 166.7 s (2:47) and remains untouched; it is not a substitute for the 5–8 minute requirement.

## 6. Human Actions Required

1. **Record the final 5–8 minute silent demo video** using `demo/DEMO_RUN_SHEET.md`; verify duration is between 5:00 and 8:00 (inclusive) and no secrets/IPs/subscription IDs/SAS tokens appear in any frame. Save under `demo/` with a new dated filename; do not delete the existing clip unless desired.
2. **Before submitting**, confirm `infra/azure/terraform.tfstate*`, `infra/azure/.terraform/`, any `terraform.tfvars`, plan files, private SSH keys, and temporary SAS/download artifacts are excluded. Do not commit/push unless explicitly desired.
3. **Optional, with explicit approval only:** delete retained CLI snapshot/recovered disk and/or clean up Azure resources (`terraform destroy`). Not performed.
4. **Optional:** measure actual Azure spend via billing/consumption tools if required by the course; current report uses clearly labeled estimates.
5. **If administrator public IP changes:** update both NSG allow rules and the storage firewall admin IP to the new `/32`, preserve all other restrictions, then refresh/verify Terraform. Never widen SSH/8080 to `0.0.0.0/0`.

## 7. Safety Confirmation

- No `terraform destroy`, resource deletion, snapshot deletion, recovered-disk deletion, Blob deletion, or `/data` file deletion was performed.
- No VM recreation, no original Managed Disk detach/format, no paid resource creation.
- Detached only the non-original recovered drill disk (resource preserved) to stop duplicate-UUID mount ambiguity; original data disk remained attached at LUN 10.
- No SSH/8080 rule opened to `0.0.0.0/0`; NSG/firewall changes limited to rotating admin allow-list to current `/32`.
- Terraform was applied only with `-refresh-only`; final plan shows zero changes/replacements/deletes.
- No secrets, private keys, SAS tokens, subscription/tenant IDs, or public IPs were added to deliverables; no fabricated screenshots, test results, or video recording.
- No GitHub commit or push was performed.
