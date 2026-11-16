<#
.SYNOPSIS
  Quick connectivity check for the Pi lab: SSH on every Pi, the Kubernetes API on the
  nodes, then `kubectl get nodes` if kubectl is available.
  (Becomes a Pester test in a later week.)
#>
[CmdletBinding()]
param(
  [string]$Gateway = '10.50.0.1',
  [string[]]$Nodes = @('10.50.0.11', '10.50.0.12', '10.50.0.13')
)

$results = foreach ($h in @($Gateway) + $Nodes) {
  $ssh = Test-NetConnection -ComputerName $h -Port 22 -WarningAction SilentlyContinue
  $api = $null
  if ($h -in $Nodes) {
    $api = (Test-NetConnection -ComputerName $h -Port 6443 -WarningAction SilentlyContinue).TcpTestSucceeded
  }
  [pscustomobject]@{ Host = $h; SSH_22 = $ssh.TcpTestSucceeded; API_6443 = $api }
}

$results | Format-Table -AutoSize

if (Get-Command kubectl -ErrorAction SilentlyContinue) {
  kubectl get nodes -o wide
}

if ($results | Where-Object { -not $_.SSH_22 }) { exit 1 }
