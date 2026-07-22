#!/usr/bin/env bash
# Enable streaming stack (Kinesis + Firehose + Lambda trigger)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INFRA_DIR="$ROOT/infrastructure"

echo "==> Enabling streaming stack for demo..."
if [[ -f "$INFRA_DIR/main.tf" ]]; then
  cd "$INFRA_DIR"
  terraform apply -auto-approve -var="enable_streaming_stack=true"
else
  echo "Terraform not found in $INFRA_DIR" >&2
  exit 1
fi

echo "==> Demo stack ready. Run: python replay/replay.py --minutes 5 --rate 200"
