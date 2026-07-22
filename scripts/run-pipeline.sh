#!/usr/bin/env bash
# Run Glue batch jobs: bronze -> silver -> gold
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
source "$SCRIPT_DIR/lib/config.sh"

REGION="${AWS_REGION:-eu-west-1}"
PROFILE="${AWS_PROFILE:-}"
SILVER_JOB="bronze-to-silver"
GOLD_JOB="silver-to-gold"

aws_args=(--region "$REGION")
if [[ -n "$PROFILE" ]]; then
  aws_args+=(--profile "$PROFILE")
fi

start_glue_job() {
  local job_name="$1"
  echo "==> Starting Glue job: $job_name"
  local run_id
  run_id="$(aws "${aws_args[@]}" glue start-job-run --job-name "$job_name" --query JobRunId --output text)"
  echo "    JobRunId: $run_id"

  while true; do
    sleep 15
    local state
    state="$(aws "${aws_args[@]}" glue get-job-run \
      --job-name "$job_name" \
      --run-id "$run_id" \
      --query 'JobRun.JobRunState' \
      --output text)"
    echo "    Status: $state"
    case "$state" in
      SUCCEEDED) break ;;
      FAILED | STOPPED | TIMEOUT | ERROR)
        echo "Glue job $job_name failed with state: $state" >&2
        exit 1
        ;;
    esac
  done
}

start_glue_job "$SILVER_JOB"
start_glue_job "$GOLD_JOB"

echo "==> Pipeline complete. Run sql/demo_queries.sql in Athena."
