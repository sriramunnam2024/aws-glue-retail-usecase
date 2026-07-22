"""DynamoDB Stream → enrich → Kinesis."""

from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from typing import Any

import boto3

KINESIS_STREAM = os.environ["KINESIS_STREAM"]
kinesis = boto3.client("kinesis")


def _decode_dynamodb_image(image: dict | None) -> dict:
    if not image:
        return {}
    payload = image.get("payload", {}).get("S")
    if payload:
        return json.loads(payload)
    return {}


def enrich(event: dict) -> dict:
    event.setdefault("ingested_at", datetime.now(timezone.utc).isoformat())
    event.setdefault("pipeline", "aws-glue-retail-usecase")
    qty = event.get("quantity", 0) or 0
    price = event.get("unit_price", 0) or 0
    event["line_total"] = round(float(qty) * float(price), 4)
    return event


def handler(event: dict, context: Any) -> dict:
    records_out = []
    for record in event.get("Records", []):
        if record.get("eventName") not in ("INSERT", "MODIFY"):
            continue
        new_image = record.get("dynamodb", {}).get("NewImage")
        payload = _decode_dynamodb_image(new_image)
        if not payload:
            continue
        enriched = enrich(payload)
        partition_key = enriched.get("customer_id", "unknown")
        records_out.append(
            {
                "Data": json.dumps(enriched).encode("utf-8"),
                "PartitionKey": str(partition_key)[:256],
            }
        )

    if not records_out:
        return {"statusCode": 200, "records": 0}

    # Kinesis PutRecords limit: 500 per call
    sent = 0
    for i in range(0, len(records_out), 500):
        chunk = records_out[i : i + 500]
        response = kinesis.put_records(StreamName=KINESIS_STREAM, Records=chunk)
        failed = response.get("FailedRecordCount", 0)
        if failed:
            raise RuntimeError(f"Kinesis PutRecords failed for {failed} records")
        sent += len(chunk)

    return {"statusCode": 200, "records": sent}
