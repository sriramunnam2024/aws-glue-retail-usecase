# Enable streaming stack (Kinesis + Firehose + Lambda trigger) for a demo session.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\lib\config.ps1"

$Region = Get-ConfigValue "AWS_REGION" "eu-west-1"
$Profile = Get-ConfigValue "AWS_PROFILE" ""
$Project = Get-ConfigValue "PROJECT_NAME" "retail-lakehouse"
$Stream = Get-ConfigValue "KINESIS_STREAM" "$Project-events"

$AwsArgs = @("--region", $Region)
if ($Profile) { $AwsArgs += @("--profile", $Profile) }

Write-Host "==> Enabling streaming stack for demo..."
Write-Host "    Region: $Region"
Write-Host "    Kinesis stream: $Stream"

# Option A: Terraform (recommended if using infrastructure/)
$InfraDir = Join-Path (Split-Path $PSScriptRoot -Parent) "infrastructure"
if (Test-Path (Join-Path $InfraDir "main.tf")) {
    Push-Location $InfraDir
    try {
        if (-not (Test-Path "terraform.tfvars")) {
            Write-Warning "Copy terraform.tfvars.example to terraform.tfvars and edit before first apply."
        }
        terraform apply -auto-approve -var="enable_streaming_stack=true"
    } finally {
        Pop-Location
    }
} else {
    Write-Host "Terraform not found — ensure Kinesis stream exists:"
    aws @AwsArgs kinesis describe-stream --stream-name $Stream 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Creating on-demand Kinesis stream..."
        aws @AwsArgs kinesis create-stream --stream-name $Stream --stream-mode-details StreamMode=ON_DEMAND
    }
}

Write-Host "==> Demo stack ready. Run: python replay\replay.py --minutes 5 --rate 200"
