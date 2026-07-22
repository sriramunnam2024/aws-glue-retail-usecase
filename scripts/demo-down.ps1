# Disable billable streaming resources between demos (~$29/mo Kinesis savings).
# Destroys: Kinesis stream, Firehose delivery stream, Lambda event source mapping.
# Keeps: DynamoDB data, S3 bronze files, Glue jobs, Iceberg tables.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\lib\config.ps1"

$Region = Get-ConfigValue "AWS_REGION" "eu-west-1"
$Profile = Get-ConfigValue "AWS_PROFILE" ""
$Project = Get-ConfigValue "PROJECT_NAME" "retail-lakehouse"
$Stream = Get-ConfigValue "KINESIS_STREAM" "$Project-events"

$AwsArgs = @("--region", $Region)
if ($Profile) { $AwsArgs += @("--profile", $Profile) }

Write-Host "==> Tearing down streaming stack (keeps S3, DynamoDB, Glue jobs)..."

$InfraDir = Join-Path (Split-Path $PSScriptRoot -Parent) "infrastructure"
if (Test-Path (Join-Path $InfraDir "main.tf")) {
    Push-Location $InfraDir
    try {
        terraform apply -auto-approve -var="enable_streaming_stack=false"
    } finally {
        Pop-Location
    }
} else {
    Write-Host "Deleting Kinesis stream: $Stream"
    aws @AwsArgs kinesis delete-stream --stream-name $Stream --enforce-consumer-deletion 2>$null
}

Write-Host "==> Done. S3 data and Glue catalog preserved."
