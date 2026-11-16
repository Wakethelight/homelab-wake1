<#
.SYNOPSIS
  Create one GitHub milestone per phase and one issue per week from the roadmap.

.NOTES
  Run ONCE from the repo root, after `gh auth login` and after the repo is pushed.
  Re-running creates duplicate issues, so don't.
#>

$phases = [ordered]@{
  'Phase 0 - Pi lab'              = '2026-11-16'
  'Phase 1 - Azure foundation'    = '2026-12-06'
  'Phase 2 - AKS and security'    = '2026-12-20'
  'Phase 3 - Helm'                = '2027-01-03'
  'Phase 4 - Lab Console and CKA' = '2027-01-31'
  'Phase 5 - AI, Arc, next cert'  = '2027-02-21'
}
foreach ($p in $phases.GetEnumerator()) {
  gh api repos/{owner}/{repo}/milestones -f "title=$($p.Key)" -f "due_on=$($p.Value)T12:00:00Z" | Out-Null
}

$weeks = @(
  @{ Phase = 'Phase 0 - Pi lab'; Title = 'Week 0 (Nov 13-15): Build the Pi lab'; Items = @(
      'Flash 3 SSDs + the Pi 4 SD card',
      'Gateway up: NAT, DHCP/DNS, Tailscale subnet route',
      '3-node HA K3s from SSD; kubectl works from the PC',
      'fsync test on all three drives; results in LEARNING.md') },
  @{ Phase = 'Phase 1 - Azure foundation'; Title = 'Week 1 (Nov 16-22): Azure foundation'; Items = @(
      'Mon: timed kubectl drills on pi-node1',
      'Tue: Terraform state storage + az CLI login',
      'Wed: GitHub OIDC federated credentials (no stored secrets)',
      'Thu: budget guardrail applied; Terraform CI on pull requests',
      'Fri: hub-spoke + NSG + UDR; verify effective routes; destroy lab env') },
  @{ Phase = 'Phase 1 - Azure foundation'; Title = 'Week 2 (Nov 23-29): Azure Policy as code'; Items = @(
      'Custom policy: deny public network access on storage',
      'Initiative + assignment via Terraform',
      'DeployIfNotExists diagnostic settings + remediation task',
      'NIST 800-53 Rev. 5 initiative in audit mode; read compliance',
      'Thanksgiving week: go light') },
  @{ Phase = 'Phase 1 - Azure foundation'; Title = 'Week 3 (Nov 30-Dec 6): Private Link and private DNS'; Items = @(
      'Storage private endpoint + private DNS zone',
      'Break the DNS link on purpose; diagnose with nslookup',
      'Runbook: Cannot reach X, the checks I run in order',
      'Applied Skill for Azure virtual networking (verify name + price)') },
  @{ Phase = 'Phase 2 - AKS and security'; Title = 'Week 4 (Dec 7-13): Private AKS in Terraform'; Items = @(
      'Azure CNI Overlay, workload identity, Entra RBAC',
      'ACR behind a private endpoint',
      'Destroy or stop the cluster after each session') },
  @{ Phase = 'Phase 2 - AKS and security'; Title = 'Week 5 (Dec 14-20): AKS security + Azure OpenAI basics'; Items = @(
      'Azure Policy for Kubernetes: deny privileged, require limits, allowed registries',
      'Key Vault secrets via CSI driver + workload identity',
      'Trivy scan in the pipeline',
      'Thu: Azure OpenAI with private endpoint + managed identity') },
  @{ Phase = 'Phase 3 - Helm'; Title = 'Week 6 (Dec 21-27): Helm as a consumer'; Items = @(
      'Repos, helm show values, install with a values file',
      'Upgrade, break, rollback; helm template and diff',
      'Prometheus + Grafana on the Pi cluster',
      'Holidays: 30 min a day is fine') },
  @{ Phase = 'Phase 3 - Helm'; Title = 'Week 7 (Dec 28-Jan 3): Helm as an author'; Items = @(
      'helm create labconsole; templates, helpers, hooks',
      'helm lint + kubeconform in CI',
      'Push chart to ACR (OCI); install on AKS with helm_release',
      'One Kustomize exercise') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 8 (Jan 4-10): Lab Console v1'; Items = @(
      'FastAPI + kubernetes client; read-only RBAC + sandbox namespace',
      'Deploy to the Pi cluster with the chart',
      'Timed CKA drills (Mondays)',
      'BOOK THE CKA EXAM') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 9 (Jan 11-17): Board + Scenarios'; Items = @(
      'Grafana Board tab',
      'Scenarios panel: 3 break/fix exercises',
      'killer.sh session 1') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 10 (Jan 18-24): Hardening + HA drills'; Items = @(
      'Console RBAC review',
      'kubeadm upgrade + HA drills on temporary Azure VMs (Terraform + cloud-init)',
      'killer.sh session 2') },
  @{ Phase = 'Phase 4 - Lab Console and CKA'; Title = 'Week 11 (Jan 25-31): Sit the CKA'; Items = @(
      'Light review only',
      'Take the exam',
      'Retro in LEARNING.md') },
  @{ Phase = 'Phase 5 - AI, Arc, next cert'; Title = 'Week 12 (Feb 1-7): APIM as AI gateway'; Items = @(
      'APIM in front of Azure OpenAI',
      'Token limits + logging',
      'ADR: hosting AI workloads, risks and data classification') },
  @{ Phase = 'Phase 5 - AI, Arc, next cert'; Title = 'Week 13 (Feb 8-14): Explain this failure'; Items = @(
      'Console button: redacted pod events/logs to Azure OpenAI via APIM',
      'Optional: private RAG with Azure AI Search') },
  @{ Phase = 'Phase 5 - AI, Arc, next cert'; Title = 'Week 14 (Feb 15-21): Arc, backups, next credential'; Items = @(
      'Azure Arc connect the Pi cluster; Policy for Kubernetes + Flux from Azure',
      'restic backups to Blob storage',
      'Pick the next credential') }
)

foreach ($w in $weeks) {
  $list = ($w.Items | ForEach-Object { "- [ ] $_" }) -join "`n"
  $body = "Details: see ROADMAP.md in the repo.`n`n$list`n`n**Friday review:** what shipped / what broke / what's next, then add it to LEARNING.md."
  gh issue create --title $w.Title --body $body --milestone $w.Phase --assignee '@me' | Out-Null
  Write-Host "Created: $($w.Title)"
}
