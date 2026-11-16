<#
.SYNOPSIS
  Fetch the K3s kubeconfig from the first server and save it as its own file
  (so it never clobbers other clusters).

.EXAMPLE
  .\scripts\Get-PiKubeconfig.ps1 -User alex
  $env:KUBECONFIG = "$HOME\.kube\pi-lab.yaml"
  kubectl get nodes -o wide
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$User,
  [string]$Server = '10.50.0.11',
  [string]$Name = 'pi-lab',
  [string]$OutFile = (Join-Path $HOME ".kube\$Name.yaml")
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path (Split-Path $OutFile) | Out-Null

$raw = ssh "$User@$Server" 'sudo cat /etc/rancher/k3s/k3s.yaml'
if ($LASTEXITCODE -ne 0 -or -not $raw) { throw "Could not read the kubeconfig from $Server (is Tailscale up and K3s installed?)" }

$text = ($raw -join "`n")
$text = $text -replace 'https://127\.0\.0\.1:6443', "https://${Server}:6443"
# K3s names everything "default"; rename so contexts are distinguishable.
$text = $text -replace '(?m)^(\s*(?:-\s+)?(?:name|cluster|user|current-context):\s*)default\s*$', ('${1}' + $Name)

Set-Content -Path $OutFile -Value $text -Encoding ascii
Write-Host "Saved $OutFile"
Write-Host "Use it:  `$env:KUBECONFIG = `"$OutFile`";  kubectl get nodes -o wide"
