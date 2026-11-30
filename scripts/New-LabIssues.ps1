<#
.SYNOPSIS
  Create one GitHub milestone per phase and one issue per week from the roadmap.

.NOTES
  Safe to re-run. By default existing issues keep their bodies and checkboxes; use -UpdateOnly to rewrite chosen ones. Existing milestones and issues are reused (matched by title),
  and any issue missing its milestone gets it attached.
  Run from anywhere inside the cloned repo, after `gh auth login`.
#>

param(
  # Regex. Existing week issues whose title matches get their body rewritten from this script
  # (this resets their checkboxes). Example: -UpdateOnly '^Week 3 '
  # Do not match weeks you have already ticked off, or their checkboxes reset too.
  [string]$UpdateOnly = ''
)

$ErrorActionPreference = 'Stop'

$repo = gh repo view --json nameWithOwner --jq '.nameWithOwner'
if ($LASTEXITCODE -ne 0 -or -not $repo) {
  throw 'gh could not find the repo. Run this from inside the cloned repo folder.'
}
Write-Host "Repo: $repo"

$phases = [ordered]@{
  'Phase 0 - Pi lab'              = '2026-11-16'
  'Phase 1 - Azure foundation'    = '2026-12-06'
  'Phase 2 - AKS and security'    = '2026-12-20'
  'Phase 3 - Helm'                = '2027-01-03'
  'Phase 4 - Lab Console and CKA' = '2027-01-31'
  'Phase 5 - AI, Arc, next cert'  = '2027-02-21'
}

$weeks = @(
  @{ Phase = 'Phase 0 - Pi lab'; Title = 'Week 0 (Nov 13-15): Build the Pi lab'; Items = @(
      'Flash 3 SSDs + the Pi 4 SD card',
      'Gateway up: NAT, DHCP/DNS, Tailscale subnet route',
      '3-node HA K3s from SSD; kubectl works from the PC',
      'fsync test on all three drives; results in LEARNING.md') },
  @{ Phase = 'Phase 1 - Azure foundation'; Title = 'Week 1 (Nov 16-22): Azure foundation'; Items = @(
      'Mon: guided kubectl drills on pi-node1',
      'Tue: Terraform state storage + az CLI login',
      'Wed: GitHub OIDC federated credentials (no stored secrets)',
      'Thu: budget guardrail applied; Terraform CI on pull requests',
      'Fri: hub-spoke + NSG + UDR; verify effective routes (Week 2 later split this env into lab-core and lab-ephemeral)') },
  @{ Phase = 'Phase 1 - Azure foundation'; Title = 'Week 2 (Nov 23-29): Azure Policy as code'; Items = @(
      'Mon: K8s session (30 min min): generate YAML, namespaces, jsonpath reps (docs/week-02.md Part K)',
      'Tue: CI: lab-ephemeral is manual-only (terraform-lab-dispatch.yml), SSH key variable, policy role for CI',
      'Wed-Thu: policy assignment in audit mode; custom policy (deny public network access on storage); lab-baseline initiative',
      'Add-on: lifecycle tag on every resource group; modules tags, resource-group, linux-vm; lab split into lab-core and lab-ephemeral; ADR 0002',
      'Fri: enforce, deny tests, exemption with expiry for the state account',
      'Overflow: lab-nightly-cleanup (destroy + sweeper + LAB_KEEP_UNTIL); NIST 800-53 Rev. 5 audit (G1); DeployIfNotExists + remediation (G2, carried to a later week)',
      'Thanksgiving week: go light' ) },
  @{ Phase = 'Phase 1 - Azure foundation'; Title = 'Week 3 (Nov 30-Dec 6): Private Link and private DNS'; Items = @(
      'Mon (core): K8s session (30 min min): Services, DNS and Endpoints; CoreDNS lookups, break/fix a selector, NetworkPolicy that allows DNS (docs/week-03.md Part K)',
      'Mon (core): setup PR: ROADMAP, README, ADR 0002 and this script updated for lab-core / lab-ephemeral',
      'Tue (core): lab-core PR: private endpoint subnet, privatelink.blob zone, VNet links (permanent); merge and confirm the apply',
      'Wed (core): lab-ephemeral PR: storage account (public access off) + private endpoint; press the apply button; prove resolution and reachability from the spoke VM',
      'Thu (core): break it three ways (unlink zone, delete record, reject connection) and diagnose each; run Invoke-LabChecks.ps1 before every commit',
      'Fri (core): runbook Cannot reach X, the checks I run in order; ADR 0003 on the state account; LEARNING.md entry',
      'Overflow: Part K Drill 12 (ConfigMap, Secret, CronJob with a purpose); lab-pulse CronJob to Discord or ntfy; ADR 0002 price column; Applied Skill (Configure secure access to your workloads using Azure networking; verify price; 72 hours between lab launches)',
      'End of week: az group list shows no rg-lab-eph-* left; LAB_KEEP_UNTIL unset') },
  @{ Phase = 'Phase 2 - AKS and security'; Title = 'Week 4 (Dec 7-13): Private AKS in Terraform'; Items = @(
      'Mon: K8s session: timed replays of Week 1-2 drills, then troubleshooting 1',
      'Azure CNI Overlay, workload identity, Entra RBAC',
      'ACR behind a private endpoint',
      'Destroy or stop the cluster after each session') },
  @{ Phase = 'Phase 2 - AKS and security'; Title = 'Week 5 (Dec 14-20): AKS security + Azure OpenAI basics'; Items = @(
      'Mon: K8s session: RBAC and ServiceAccounts, auth can-i',
      'Azure Policy for Kubernetes: deny privileged, require limits, allowed registries',
      'Key Vault secrets via CSI driver + workload identity',
      'Trivy scan in the pipeline',
      'Thu: Azure OpenAI with private endpoint + managed identity') },
  @{ Phase = 'Phase 3 - Helm'; Title = 'Week 6 (Dec 21-27): Helm as a consumer'; Items = @(
      'Mon: K8s session: Helm as a consumer',
      'Repos, helm show values, install with a values file',
      'Upgrade, break, rollback; helm template and diff',
      'Prometheus + Grafana on the Pi cluster',
      'Holidays: 30 min a day is fine') },
  @{ Phase = 'Phase 3 - Helm'; Title = 'Week 7 (Dec 28-Jan 3): Helm as an author'; Items = @(
      'Mon: K8s session: Helm authoring plus one Kustomize exercise',
      'helm create labconsole; templates, helpers, hooks',
      'helm lint + kubeconform in CI',
      'Push chart to ACR (OCI); install on AKS with helm_release',
      'One Kustomize exercise') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 8 (Jan 4-10): Lab Console v1'; Items = @(
      'FastAPI + kubernetes client; read-only RBAC + sandbox namespace',
      'Deploy to the Pi cluster with the chart',
      'Mon: K8s session: timed CKA drills (scheduling, storage)',
      'BOOK THE CKA EXAM') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 9 (Jan 11-17): Board + Scenarios'; Items = @(
      'Mon: K8s session: review killer.sh misses, timed drills',
      'Grafana Board tab',
      'Scenarios panel: 3 break/fix exercises',
      'killer.sh session 1') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 10 (Jan 18-24): Hardening + HA drills'; Items = @(
      'Mon: K8s session: etcd backup/restore and kubeadm upgrade drills',
      'Console RBAC review',
      'kubeadm upgrade + HA drills on temporary Azure VMs (Terraform + cloud-init)',
      'killer.sh session 2') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 11 (Jan 25-31): Sit the CKA'; Items = @(
      'Mon: K8s session: light replay only',
      'Light review only',
      'Take the exam',
      'Retro in LEARNING.md') },
  @{ Phase = 'Phase 5 - AI, Arc, next cert'; Title = 'Week 12 (Feb 1-7): APIM as AI gateway'; Items = @(
      'Mon: K8s session (30 min): maintenance replay from memory',
      'APIM in front of Azure OpenAI',
      'Token limits + logging',
      'ADR: hosting AI workloads, risks and data classification') },
  @{ Phase = 'Phase 5 - AI, Arc, next cert'; Title = 'Week 13 (Feb 8-14): Explain this failure'; Items = @(
      'Mon: K8s session (30 min): maintenance replay from memory',
      'Console button: redacted pod events/logs to Azure OpenAI via APIM',
      'Optional: private RAG with Azure AI Search') },
  @{ Phase = 'Phase 5 - AI, Arc, next cert'; Title = 'Week 14 (Feb 15-21): Arc, backups, next credential'; Items = @(
      'Mon: K8s session (30 min): maintenance replay from memory',
      'Azure Arc connect the Pi cluster; Policy for Kubernetes + Flux from Azure',
      'restic backups to Blob storage',
      'Pick the next credential') }
)

# ---- Milestones: create any that are missing ---------------------------------------------------
# PS 5.1: ConvertFrom-Json hands back an array as ONE object. Put it in a variable first, then
# enumerate it with foreach, so every element is a separate issue/milestone.
$msJson = gh api "repos/$repo/milestones?state=all&per_page=100" | ConvertFrom-Json
$existingMs = @(foreach ($m in $msJson) { $m })
if ($LASTEXITCODE -ne 0) { throw 'Could not list milestones.' }

foreach ($p in $phases.GetEnumerator()) {
  if ($existingMs.title -contains $p.Key) {
    Write-Host "Milestone exists:  $($p.Key)"
    continue
  }
  # Send a JSON body on stdin instead of repeated -f flags.
  $json = @{ title = $p.Key; due_on = "$($p.Value)T12:00:00Z" } | ConvertTo-Json -Compress
  $json | gh api --method POST "repos/$repo/milestones" --input - | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Could not create milestone '$($p.Key)'." }
  Write-Host "Milestone created: $($p.Key)"
}

# ---- Issues: reuse by title, create the rest, make sure each has its milestone -----------------
$issueJson = gh issue list --state all --limit 200 --json number,title | ConvertFrom-Json
$existingIssues = @(foreach ($i in $issueJson) { $i })
if ($LASTEXITCODE -ne 0) { throw 'Could not list issues.' }

foreach ($w in $weeks) {
  $list = ($w.Items | ForEach-Object { "- [ ] $_" }) -join "`n"
  $body = "Details: see ROADMAP.md and the matching docs/week-NN.md in the repo.`n`n$list`n`n**Friday review:** what shipped / what broke / what's next, then add it to LEARNING.md."
  $match = $existingIssues | Where-Object { $_.title -eq $w.Title } | Select-Object -First 1

  if ($match) {
    gh issue edit $match.number --milestone $w.Phase | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not set the milestone on issue #$($match.number)." }
    if ($UpdateOnly -and $w.Title -match $UpdateOnly) {
      # Body goes in on stdin, like the milestone JSON, so PowerShell can't mangle quotes.
      $body | gh issue edit $match.number --body-file - | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "Could not update the body of issue #$($match.number)." }
      Write-Host "Issue #$($match.number) body rewritten: $($w.Title)"
    } else {
      Write-Host "Issue #$($match.number) updated: $($w.Title)"
    }
    continue
  }

  gh issue create --title $w.Title --body $body --milestone $w.Phase --assignee '@me' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Could not create issue '$($w.Title)'." }
  Write-Host "Issue created: $($w.Title)"
}

Write-Host ''
Write-Host 'Done. Check:  gh issue list --milestone "Phase 1 - Azure foundation"'
