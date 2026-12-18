# CloudVault Azure Bonus — Silent Demo Run Sheet (5–8 Minutes)

**Purpose:** Record the final required 5–8 minute silent walkthrough of the deployed CloudVault Azure bonus environment.  
**Status:** **BLOCKED** — human recording required. The existing `demo/2026-12-17 21-16-04.mkv` is **166.7 seconds (2:47)**, below the 5–8 minute requirement, and is not claimed as the final video. Do not modify or delete it unless desired after recording a compliant replacement.

## 0. Recordings Ground Rules

- **Target length:** 7:00–7:30 (hard requirement 5:00–8:00). Keep each segment close to the timestamps below; if a command runs slowly, slow narration-free pan/zoom rather than cutting content.
- **Format:** screen recording only; **no microphone narration**, no music, no cursor effects needed; 1080p or 720p, 30 fps, readable terminal font (16–18 pt). Cursor visible.
- **No fabrication:** record the actual live terminal/browser. Do not paste fake output, do not replay old screenshots as live commands (it is fine to show the existing evidence screenshots when explaining historical drill results; label them as evidence).
- **Redaction:** never show in frame: subscription/tenant/principal IDs, SAS tokens or URLs, private keys, `terraform.tfstate` content, `.terraform/`, `terraform.tfvars`, account keys, or the Azure public IP / admin IP. Close unrelated browser tabs, notifications, and terminals before recording.
- **Preparation before recording starts (not recorded):**
  1. Confirm admin IP is current and access works: `curl -fsS "http://$AZURE_PUBLIC_IP:8080/health"` returns `{"status":"ok"}` and SSH succeeds.
  2. Export variables in the recording shell (do **not** type the values on camera):
     ```bash
     export AZURE_PUBLIC_IP='<current-azure-public-ip>'
     export RG='cloudvault-rg'
     export VM_NAME='cloudvault-vm'
     export STORAGE_ACCOUNT='cloudvaultgcm1u3'
     export CONTAINER='cloudvault-blobs'
     ```
  3. Configure SSH alias `cloudvault` in `~/.ssh/config` (not committed) pointing to the VM with the existing key, user `azureuser`, and host key checking enabled. In recorded commands use `ssh cloudvault` so the public IP is not shown.
  4. Start a local tunnel for the browser segment in a separate terminal (address bar shows only `localhost`):
     ```bash
     ssh -N -L 8080:127.0.0.1:8080 cloudvault
     ```
     Keep it running until the browser segment ends.
  5. Pre-open in tabs/terminals (do not show secrets):
     - Terminal A at project root `/data/Projects/Web/azure-cloud-bonus` (for Terraform/report segments).
     - Terminal B logged into Azure CLI (for `az` read-only commands).
     - Terminal C with `ssh cloudvault` connected (for VM checks).
     - Browser tab `http://localhost:8080` (CloudVault UI), and files `report/azure-cloud-bonus-report.md` (architecture diagram) and `report/evidence-index.md` available in an editor/viewer.
  6. Verify `az` output queries below redact IPs with `sed -E 's/([0-9]{1,3}\.){3}[0-9]{1,3}/<redacted-ip>/g'`. Run each once off-camera first to confirm it renders cleanly.
  7. Close any terminal showing `terraform output`, `az account show`, env dumps, or SAS values.

## 1. Timed Run Sheet

### 0:00–0:25 — Title and objective (25 s)

- Show the project repository root in editor/terminal or a simple title card created from the project README:
  - “CloudVault on Microsoft Azure — CSE363 Azure Cloud Bonus”
  - “Existing Flask + Docker app deployed on Azure Linux VM; Denmark East”
- Briefly show `README.md` top section. No commands needed.

### 0:25–1:20 — Deployed architecture and resource choices (55 s)

- Open `report/azure-cloud-bonus-report.md` §2.1 and show the deployed architecture diagram. Scroll slowly over the diagram and the §2.2 resource-choice table.
- On screen highlight: `Standard_B1ms`, Ubuntu 24.04 LTS, `denmarkeast`, VNet `10.20.0.0/16` with public `10.20.1.0/24` and private `10.20.2.0/24`, NSG admin-`/32` ingress, 32 GiB Managed Disk at `/data`, private Blob container, VM managed identity.

### 1:20–2:05 — Terraform source, validation, and no-drift proof (45 s)

In Terminal A at project root:

```bash
cd infra/azure
export PATH=/tmp/opencode/tfbin:$PATH
terraform fmt -check -recursive && echo 'fmt: PASS'
terraform validate
terraform plan -detailed-exitcode -no-color | tail -8
```

- Show `fmt: PASS`, `Success! The configuration is valid.`, and `No changes. Your infrastructure matches the configuration.`
- Briefly show `git status --short` and `.gitignore` entries proving `terraform.tfstate*`, `.terraform/`, and `terraform.tfvars` are not tracked/submitted. Do **not** open state files.
- Note on-screen (or via a small caption card): “State refreshed with `-refresh-only`; 0 added, 0 changed, 0 destroyed; final plan exit 0.”

### 2:05–2:55 — Azure CLI: VM, disk, network restrictions (50 s)

In Terminal B:

```bash
az vm show -d -g "$RG" -n "$VM_NAME" \
  --query "{name:name,powerState:powerState,size:hardwareProfile.vmSize,location:location,image:storageProfile.imageReference.sku}" -o table

az vm show -g "$RG" -n "$VM_NAME" \
  --query "storageProfile.dataDisks[].{lun:lun,name:name,sizeGB:diskSizeGB,caching:caching}" -o table

az network nic list-effective-nsg -g "$RG" -n cloudvault-nic \
  --query "value[0].effectiveSecurityRules[?direction=='Inbound'].{priority:priority,name:name,access:access,protocol:protocol,source:sourceAddressPrefix,destPort:destinationPortRange}" \
  -o table | sed -E 's/([0-9]{1,3}\.){3}[0-9]{1,3}/<redacted-ip>/g'
```

- Expected on screen: `VM running` / `Standard_B1ms` / `denmarkeast`; data disk only `cloudvault-data` LUN 10 size 32 caching None; effective NSG allowing TCP 22 and 8080 only from `<redacted-ip>/32`, then `DenyAllOtherInbound` and default deny. Mention the admin `/32` was rotated in place during QA; old IP removed; never `0.0.0.0/0`.

### 2:55–3:55 — Live CloudVault website, upload/download, persistence (60 s)

1. In Terminal B (external path via Azure public IP, URL not printed except variable name; output shows only status/result):

```bash
echo "External /health: $(curl -fsS "http://$AZURE_PUBLIC_IP:8080/health")"
curl -sS -o /dev/null -w 'External / HTTP %{http_code}\n' "http://$AZURE_PUBLIC_IP:8080/"
```

2. Switch to browser tab `http://localhost:8080` (tunnel to VM): show the CloudVault page, stored `cv-demo.txt` row with download link.
3. Upload a small synthetic text file through the UI (have `/tmp/cloudvault-demo-record.txt` pre-created, e.g. `printf 'CloudVault Azure demo recording\n' > /tmp/cloudvault-demo-record.txt` done before recording). Show success banner and the new file row.
4. In Terminal B download it via the external endpoint (or click UI download) and verify integrity without printing IP:

```bash
curl -fsS -o /tmp/dl-record.txt "http://$AZURE_PUBLIC_IP:8080/files/cloudvault-demo-record.txt"
cmp /tmp/cloudvault-demo-record.txt /tmp/dl-record.txt && echo 'UPLOAD/DOWNLOAD SHA MATCH: PASS'
sha256sum /tmp/cloudvault-demo-record.txt /tmp/dl-record.txt
```

5. In Terminal C (SSH to VM) show persistence on `/data` and container health/mounts/logs:

```bash
docker inspect cloudvault --format 'status={{.State.Status}} health={{.State.Health.Status}} restarts={{.RestartCount}}'
findmnt /data
ls -l /data/cv-demo.txt /data/cloudvault-demo-record.txt
docker logs --tail 5 cloudvault
```

- Show `/data` is `/dev/sda` ext4 via LUN 10 (`ls -l /dev/disk/azure/scsi1/lun10`), container healthy, logs clean of Gunicorn control-socket errors. (Optional if time: restart container and re-check file persists, but do not exceed 8:00; if skipped, state it was verified in QA.)
- Clean up synthetic file before ending segment (not essential for recording but keeps `/data` tidy): `rm -f /data/cloudvault-demo-record.txt` (via SSH as `azureuser`; if permission requires `sudo rm -f /data/cloudvault-demo-record.txt`). Leave `cv-demo.txt` intact.

### 3:55–4:45 — Managed Disk, snapshot, recovery evidence, disk fix (50 s)

- Open `screenshots/azure-managed-disk-persistence.png` and `screenshots/azure-snapshot-recovery-verification.png` in image viewer (label as recorded recovery-drill evidence from 2026-12-17).
- In Terminal B (redact IPs) show current disk/snapshot/recovered-disk state:

```bash
az disk show -g "$RG" -n cloudvault-data \
  --query "{name:name,sizeGB:diskSizeGB,sku:sku.name,diskState:diskState}" -o table

az snapshot show -g "$RG" -n cloudvault-data-snap-20261217181020 \
  --query "{name:name,sizeGB:diskSizeGB,state:provisioningState,timeCreated:timeCreated}" -o table

az disk show -g "$RG" -n cloudvault-data-recovered \
  --query "{name:name,sizeGB:diskSizeGB,diskState:diskState,provisioningState:provisioningState}" -o table
```

- Explain: snapshot `Succeeded`; recovery drill attached restored disk at LUN 11 read-only and verified `/data/cv-demo.txt` SHA256 + `cmp` identical; **QA finding:** clone shared the original ext4 UUID and could mount at `/data` after reboot, so the recovered disk was detached (preserved `Unattached`, not deleted) and original LUN 10 remounted. Do not recreate/attach/delete disks during recording.

### 4:45–5:30 — Storage Account, private Blob, Entra ID, SAS evidence (45 s)

- Open `screenshots/azure-blob-private-container.png`, `screenshots/azure-blob-upload-download.png`, and `screenshots/azure-blob-sas-verification.png` (mention SAS token was redacted and expired; do not generate a new SAS on camera).
- In Terminal B show private container and Entra ID download integrity (no keys, no SAS):

```bash
az storage container show --account-name "$STORAGE_ACCOUNT" --name "$CONTAINER" --auth-mode login \
  --query "{name:name,publicAccess:properties.publicAccess}" -o json

az storage blob download --account-name "$STORAGE_ACCOUNT" --container-name "$CONTAINER" \
  --name cv-demo.txt --file /tmp/blob-cv-demo.txt --auth-mode login --no-progress --only-show-errors
sha256sum /tmp/blob-cv-demo.txt
ssh cloudvault 'sudo cat /data/cv-demo.txt' | sha256sum
echo 'Blob and Managed Disk file match'
rm -f /tmp/blob-cv-demo.txt
```

- Both SHA256 values must show `a1fa4e11818950a59165077cac0be324de0377ff7e66ef3ee0e62944ccc63c52`; container shows `"publicAccess": null`. Briefly note shared key disabled, firewall default Deny with VM IP, admin IP (redacted), and public-subnet service endpoint.

### 5:30–6:15 — RBAC and least privilege (45 s)

- Open `screenshots/azure-rbac-least-privilege.png` (IDs redacted).
- In Terminal B show role assignments with identifiers stripped (use `--query` selecting only role/scope/principalType; scope contains subscription ID, so sanitize with `sed -E 's#/subscriptions/[^/]+#/subscriptions/<redacted>#g'`):

```bash
az role assignment list --scope "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RG/providers/Microsoft.Storage/storageAccounts/$STORAGE_ACCOUNT" \
  --query "[].{role:roleDefinitionName,principalType:principalType,scope:scope}" -o table \
  | sed -E 's#/subscriptions/[^/ ]+#/subscriptions/<redacted>#g'
```

- Note: `az account show` output itself is never printed—only its subscription id is used in the scope argument; if concerned, skip the live command and rely on the already-verified screenshot + report. State the two assignments: deploying user has `Storage Blob Data Contributor` at storage-account scope; VM system-assigned managed identity has the same role scoped only to container `cloudvault-blobs`. Acknowledge pre-existing subscription `Owner` limitation.

### 6:15–7:15 — Comparison, costs, QA fixes, limitations, conclusion (60 s)

- Open `report/azure-cloud-bonus-report.md` §9 (AWS vs Azure table) and §10.3/§10.5. Scroll slowly over:
  - comparison dimensions (compute, networking, storage, IAM, pricing/resource management, deployment);
  - cost table labeled estimates, not invoice, actual spend **NOT VERIFIED**;
  - QA remediation log rows: stale admin IP fixed, duplicate-UUID mount fixed by detaching/preserving recovered disk, Gunicorn control socket fixed, Terraform refresh-only consistency.
- End on §10.4 conclusion and `PROJECT_STATUS.md` deliverables/remaining manual item. Final frame: “Deployed and verified; final demo recording complete; no destructive cleanup performed.”

**Target stop: 7:15** (acceptable range 5:00–8:00).

## 2. Recording and Validation (Human)

1. **Start screen recorder** (OBS Studio, Peek, GNOME Screen Cast, or equivalent) capturing the whole screen or selected windows at 1920×1080/1280×720, 30 fps, no microphone. Stop after the conclusion.
2. **Save** as `demo/cloudvault-azure-demo-YYYY-MM-DD.mkv` or `.mp4` under `demo/` (keep the existing `2026-12-17 21-16-04.mkv` untouched).
3. **Check duration** is between 300 and 480 seconds (5:00–8:00). Use a media player's properties, or if `ffprobe` is available:
   ```bash
   ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 demo/cloudvault-azure-demo-YYYY-MM-DD.mp4
   ```
   If `ffprobe` is not installed, verify duration in VLC/other player and note the displayed length.
4. **Check content:** no public IP/admin IP, subscription/tenant/principal IDs, SAS token/URL, private key, account key, or Terraform state is visible in any frame. If any leaks, re-record or blur them before submission.
5. **Check audio:** track absent or silent (muted recording).
6. **Update project status/checklist** after a compliant video exists: mark the demo video item **PASS** in `report/submission-checklist.md` and `PROJECT_STATUS.md`, and update `report/evidence-index.md` §6.3 if desired. Do not claim a video before it exists and is verified.
7. **Safety during recording:** do not run `terraform apply`, `terraform destroy`, `az vm delete`, disk/snapshot deletions, `az group delete`, or attach/detach operations. Only read-only inspection, one controlled synthetic upload/download, and cleanup of that synthetic test file are in scope. Never widen NSG/firewall rules.
