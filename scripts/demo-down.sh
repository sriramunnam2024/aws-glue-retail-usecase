#!/usr/bin/env bash
# Disable billable streaming resources between demos
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INFRA_DIR="$ROOT/infrastructure"

echo "==> Tearing down streaming stack (keeps S3, DynamoDB, Glue jobs)..."
if [[ -f "$INFRA_DIR/main.tf" ]]; then
  cd "$INFRA_DIR"
  terraform apply -auto-approve -var="enable_streaming_stack=false"
else
  echo "Terraform not found in $INFRA_DIR" >&2
  exit 1
fi

echo "==> Done. S3 data and Glue catalog preserved."
