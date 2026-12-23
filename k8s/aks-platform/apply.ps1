# Run on the PC in PowerShell, logged in to az. Fills in secret-demo.yaml and applies it to the
# private cluster through "az aks command invoke". The IDs stay out of the repo.
# Bash twin: apply.sh. Change both together.
param(
    [string]$Vault = 'kv-ephwake-lab1',
    [string]$ResourceGroup = 'rg-lab-eph-compute',
    [string]$Cluster = 'aks-lab-eph'
)
$ErrorActionPreference = 'Stop'

$clientId = az identity show -g rg-lab-core-platform -n id-aks-vault-reader --query clientId -o tsv
$tenantId = az account show --query tenantId -o tsv
if (-not $clientId -or -not $tenantId) { throw 'Could not read the IDs from Azure. Run az login first.' }

$yaml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'secret-demo.yaml'))
$yaml = $yaml.Replace('__CLIENT_ID__', $clientId).Replace('__TENANT_ID__', $tenantId).Replace('__VAULT__', $Vault)

# The filled-in copy goes to a temp folder, never the repo. WriteAllText writes UTF-8 without a BOM.
$tmp = Join-Path ([IO.Path]::GetTempPath()) "aks-platform-$PID"
New-Item -ItemType Directory -Path $tmp | Out-Null
Push-Location $tmp
try {
    [IO.File]::WriteAllText((Join-Path $tmp 'secret-demo.yaml'), $yaml)
    az aks command invoke -g $ResourceGroup -n $Cluster --file secret-demo.yaml `
        --command "kubectl apply -f secret-demo.yaml && kubectl -n platform rollout status deploy/secret-demo --timeout=50s"
    if ($LASTEXITCODE -ne 0) { throw "az aks command invoke failed (exit code $LASTEXITCODE)." }
}
finally {
    Pop-Location
    Remove-Item -Recurse -Force $tmp
}
