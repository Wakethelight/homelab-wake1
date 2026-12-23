# One-time, run by a person on the PC in PowerShell. Creates the Entra identity for the triage agent
# on the Pi cluster and lets it call models on one Foundry account, nothing else.
# Run it again to rotate: it adds a new secret and leaves the old one working until you remove it.
# Bash twin: new-triage-identity.sh. Change both together.
param(
    [string]$Foundry = 'aif-ephwake-lab1',
    [string]$EndDate = '2027-03-31'
)
$ErrorActionPreference = 'Stop'
$name = 'sp-lab-triage'

# A failed az command does not stop PowerShell by itself, so check after each one.
function Assert-Az([string]$Step) {
    if ($LASTEXITCODE -ne 0) { throw "$Step failed (az exit code $LASTEXITCODE)." }
}

$tenantId = az account show --query tenantId -o tsv
Assert-Az 'Reading the tenant'
$scope = az cognitiveservices account show -g rg-lab-core-platform -n $Foundry --query id -o tsv
Assert-Az "Finding Foundry account $Foundry (apply lab-core first)"

$appId = az ad app list --filter "displayName eq '$name'" --query "[0].appId" -o tsv
Assert-Az 'Looking up the app'
if (-not $appId) {
    $appId = az ad app create --display-name $name --query appId -o tsv
    Assert-Az 'Creating the app'
    Write-Host "Created app $name"
}

$spId = az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
Assert-Az 'Looking up the service principal'
if (-not $spId) {
    $spId = az ad sp create --id $appId --query id -o tsv
    Assert-Az 'Creating the service principal'
    Start-Sleep -Seconds 15   # a new principal takes a moment to be visible everywhere
}

az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
    --role "Cognitive Services OpenAI User" --scope $scope --output none
Assert-Az 'Assigning the role'

$secret = az ad app credential reset --id $appId --append --display-name pi-cluster `
    --end-date $EndDate --query password -o tsv --only-show-errors
Assert-Az 'Creating the client secret'

# Write-Host, not Write-Output, so the secret cannot be piped into a file by accident.
Write-Host ''
Write-Host 'Put these in Bitwarden now (item: sp-lab-triage). The secret is shown once.'
Write-Host "  tenant:   $tenantId"
Write-Host "  client:   $appId"
Write-Host "  secret:   $secret"
Write-Host "  endpoint: https://$Foundry.openai.azure.com"
Write-Host "  expires:  $EndDate"
