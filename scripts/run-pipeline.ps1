# Run Glue batch jobs: bronze → silver → gold
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\lib\config.ps1"

$Region = Get-ConfigValue "AWS_REGION" "eu-west-1"
$Profile = Get-ConfigValue "AWS_PROFILE" ""
$SilverJob = "bronze-to-silver"
$GoldJob = "silver-to-gold"

$AwsArgs = @("--region", $Region)
if ($Profile) { $AwsArgs += @("--profile", $Profile) }

function Start-GlueJob($JobName) {
    Write-Host "==> Starting Glue job: $JobName"
    $run = aws @AwsArgs glue start-job-run --job-name $JobName | ConvertFrom-Json
    $runId = $run.JobRunId
    Write-Host "    JobRunId: $runId"

    do {
        Start-Sleep -Seconds 15
        $status = aws @AwsArgs glue get-job-run --job-name $JobName --run-id $runId | ConvertFrom-Json
        $state = $status.JobRun.JobRunState
        Write-Host "    Status: $state"
    } while ($state -in @("STARTING", "RUNNING", "STOPPING"))

    if ($state -ne "SUCCEEDED") {
        throw "Glue job $JobName failed with state: $state"
    }
}

Start-GlueJob $SilverJob
Start-GlueJob $GoldJob

Write-Host "==> Pipeline complete. Run sql/demo_queries.sql in Athena."
