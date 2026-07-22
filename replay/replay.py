#!/usr/bin/env python3
"""Replay UCI Online Retail CSV rows into DynamoDB as streaming events."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

import boto3
import pandas as pd
from botocore.exceptions import ClientError
from dotenv import load_dotenv

load_dotenv()

BATCH_SIZE = 25  # DynamoDB BatchWriteItem limit


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Replay Online Retail data to DynamoDB")
    parser.add_argument("--minutes", type=float, default=5.0, help="Max runtime in minutes")
    parser.add_argument("--rate", type=float, default=float(os.getenv("DEFAULT_RATE", "200")))
    parser.add_argument("--max-rows", type=int, default=None)
    parser.add_argument(
        "--skip",
        type=int,
        default=0,
        help="Number of dataset rows to skip before replay (0-based, after cleanup)",
    )
    parser.add_argument("--table", default=os.getenv("DYNAMODB_TABLE", "retail-lakehouse-events"))
    parser.add_argument("--csv", default=os.getenv("REPLAY_DATA_PATH", os.getenv("REPLAY_CSV_PATH", "data/online_retail.xlsx")))
    parser.add_argument("--region", default=os.getenv("AWS_REGION", "eu-west-1"))
    parser.add_argument("--dry-run", action="store_true")
    return parser.parse_args()


def make_event_id(row: dict, row_index: int) -> str:
    raw = "|".join(
        [
            str(row.get(k, ""))
            for k in ("InvoiceNo", "StockCode", "Quantity", "InvoiceDate", "CustomerID", "Description")
        ]
        + [str(row_index)]
    )
    return hashlib.sha256(raw.encode()).hexdigest()[:32]


def row_to_item(row: pd.Series, row_index: int) -> dict:
    invoice_date = row.get("InvoiceDate")
    if pd.isna(invoice_date):
        invoice_date_str = None
    elif hasattr(invoice_date, "isoformat"):
        invoice_date_str = invoice_date.isoformat()
    else:
        invoice_date_str = str(invoice_date)

    customer_id = row.get("CustomerID")
    if pd.isna(customer_id):
        customer_id = "UNKNOWN"

    event = {
        "event_id": make_event_id(row.to_dict(), row_index),
        "invoice_no": str(row.get("InvoiceNo", "")),
        "stock_code": str(row.get("StockCode", "")),
        "description": str(row.get("Description", ""))[:500],
        "quantity": int(row.get("Quantity", 0)),
        "unit_price": float(row.get("UnitPrice", 0)),
        "customer_id": str(customer_id),
        "country": str(row.get("Country", "")),
        "invoice_date": invoice_date_str,
        "row_index": row_index,
        "replayed_at": datetime.now(timezone.utc).isoformat(),
        "source": "online-retail-replay",
    }
    event["event_sk"] = (
        f"{invoice_date_str}#{event['invoice_no']}#{event['stock_code']}#{event['quantity']}#{row_index}"
    )
    return event


def dynamodb_item(event: dict) -> dict:
    return {
        "event_id": {"S": event["event_id"]},
        "customer_id": {"S": event["customer_id"]},
        "event_sk": {"S": event["event_sk"]},
        "payload": {"S": json.dumps(event)},
    }


def dedupe_items(items: list[dict]) -> list[dict]:
    """BatchWriteItem rejects duplicate primary keys within the same request."""
    seen: set[tuple[str, str]] = set()
    unique: list[dict] = []
    for item in items:
        key = (item["event_id"]["S"], item["event_sk"]["S"])
        if key in seen:
            continue
        seen.add(key)
        unique.append(item)
    return unique


def batch_write(table_name: str, items: list[dict], client) -> int:
    written = 0
    for i in range(0, len(items), BATCH_SIZE):
        chunk = dedupe_items(items[i : i + BATCH_SIZE])
        if not chunk:
            continue
        request = {table_name: [{"PutRequest": {"Item": item}} for item in chunk]}
        try:
            response = client.batch_write_item(RequestItems=request)
            unprocessed = response.get("UnprocessedItems", {})
            while unprocessed:
                time.sleep(0.2)
                response = client.batch_write_item(RequestItems=unprocessed)
                unprocessed = response.get("UnprocessedItems", {})
            written += len(chunk)
        except ClientError as exc:
            print(f"Batch write error: {exc}", file=sys.stderr)
            raise
    return written


def load_dataset(path: str) -> pd.DataFrame:
    data_path = Path(path)
    if not data_path.exists():
        raise FileNotFoundError(
            f"Dataset not found: {data_path}\n"
            "Download Online Retail from UCI and save to data/online_retail.xlsx or data/online_retail.csv"
        )

    suffix = data_path.suffix.lower()
    if suffix in (".xlsx", ".xls"):
        df = pd.read_excel(data_path)
    elif suffix == ".csv":
        df = pd.read_csv(data_path, encoding="latin-1")
    else:
        raise ValueError(f"Unsupported format '{suffix}'. Use .xlsx, .xls, or .csv")

    df = df.dropna(subset=["InvoiceNo", "StockCode"], how="any")
    return df


def main() -> int:
    args = parse_args()
    df = load_dataset(args.csv)
    total_rows = len(df)
    skip = max(args.skip, 0)
    if skip >= total_rows:
        print(f"Nothing to replay: --skip {skip} >= dataset size {total_rows}", file=sys.stderr)
        return 1

    end = total_rows
    if args.max_rows is not None:
        end = min(skip + args.max_rows, total_rows)
    df = df.iloc[skip:end]

    print(f"Loaded {len(df)} rows from {args.csv} (dataset rows {skip}-{end - 1} of {total_rows - 1})")
    print(f"Target: {args.rate} events/sec for up to {args.minutes} min -> table {args.table}")

    if args.dry_run:
        sample = row_to_item(df.iloc[0], skip)
        print(json.dumps(sample, indent=2))
        return 0

    client = boto3.client("dynamodb", region_name=args.region)
    deadline = time.monotonic() + args.minutes * 60
    interval = 1.0 / max(args.rate, 1)
    total_written = 0
    buffer: list[dict] = []

    for offset, (_, row) in enumerate(df.iterrows()):
        if time.monotonic() >= deadline:
            print(f"Time limit reached after {offset} rows in this batch")
            break

        row_index = skip + offset
        buffer.append(dynamodb_item(row_to_item(row, row_index)))

        if len(buffer) >= BATCH_SIZE:
            total_written += batch_write(args.table, buffer, client)
            buffer.clear()
            if total_written % 1000 == 0:
                print(f"  written: {total_written}")
            time.sleep(interval * BATCH_SIZE)

    if buffer:
        total_written += batch_write(args.table, buffer, client)

    print(f"Done. Wrote {total_written} events to {args.table}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
