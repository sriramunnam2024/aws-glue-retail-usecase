# Architecture

## Overview

This project simulates a real-time retail analytics pipeline using the UCI Online Retail dataset. Events are replayed on demand, flow through managed AWS streaming services, land in S3, and are refined into Iceberg tables using a medallion pattern.

## Design principles

1. **On-demand, not always-on** — resources are created for demos and destroyed afterward.
2. **Batch over streaming Glue** — silver/gold transforms run as scheduled or manual Glue batch jobs.
3. **GitHub-safe** — no account IDs, secrets, or private data in source control.
4. **Recruiter-readable** — clear runbook, architecture diagram, and sample queries.

## Data flow

### Ingest (bronze)

1. **Replay script** reads CSV rows and writes JSON events to DynamoDB (`BatchWriteItem`).
2. **DynamoDB Streams** emits `NEW_IMAGE` records on each insert.
3. **Lambda** normalizes the payload, adds metadata (`event_id`, `ingested_at`, `source`), and calls `PutRecords` on Kinesis.
4. **Firehose** consumes Kinesis, buffers records, and writes **gzip JSON** to `s3://<bucket>/bronze/events/`.

Partitioning: `year=YYYY/month=MM/day=DD/` (Firehose dynamic prefix).

### Transform (silver)

Glue batch job `bronze-to-silver`:

- Reads bronze Parquet from S3
- Applies schema, types, and deduplication on `event_id`
- Writes Iceberg table `silver.events` partitioned by `event_date`

### Aggregate (gold)

Glue batch job `silver-to-gold`:

- Reads `silver.events`
- Builds analyst-friendly tables, e.g.:
  - `gold.daily_revenue` — revenue by day and country
  - `gold.top_products` — top SKUs by quantity/revenue

### Query

- Tables registered in **Glue Data Catalog**
- Queried via **Athena** (engine v3 supports Iceberg)

## AWS services

| Service | Role | Idle cost if kept |
|---------|------|-------------------|
| DynamoDB | Event store (on-demand) | ~$0 when empty |
| DynamoDB Streams | Change capture | Included |
| Lambda | Enrich + forward | $0 until invoked |
| Kinesis | Stream buffer | **~$29/mo** — delete between demos |
| Firehose | S3 delivery | ~$0.03/GB ingested — destroyed with `demo-down` |
| S3 | Data lake storage | Pennies |
| Glue | Batch ETL + catalog | $0 until jobs run |
| Athena | SQL analytics | Per TB scanned |

## Medallion layers

```
bronze/   raw events, append-only, schema-on-read
silver/   cleaned, typed, deduplicated Iceberg tables
gold/     business aggregates for dashboards and demos
```

## Alternatives considered

| Option | Verdict |
|--------|---------|
| Glue Streaming 24/7 | Rejected — too expensive for learning |
| Lambda → S3 directly (skip Kinesis) | Valid simplification; kept Kinesis for portfolio breadth |
| EMR Serverless | Heavier ops; Glue is sufficient here |
| Delta Lake | Iceberg chosen for Athena/Glue native support |

## Idempotency

- Each replayed row gets a deterministic `event_id` (hash of invoice + stock code + quantity + invoice date + row index).
- Silver job uses dedup on `event_id` so re-runs are safe.

See [CHECKPOINTING.md](CHECKPOINTING.md) for what happens when Kinesis/Firehose are destroyed between demos.
