# Checkpointing in an on-demand demo pipeline

This project tears down Kinesis and Firehose between demos. Here is what that means for data durability and reprocessing.

## Layer-by-layer

| Layer | Durable? | Checkpoint / cursor | After `demo-down` |
|-------|----------|---------------------|-------------------|
| **DynamoDB** | Yes | N/A (source of truth) | Data kept |
| **DynamoDB Streams** | ~24h window | Lambda event source mapping | Mapping removed; stream on table remains |
| **Lambda** | N/A | Iterator on DynamoDB stream | Disconnected (no invocations) |
| **Kinesis** | 24h retention | Per-shard sequence numbers | **Stream deleted — in-flight data lost** |
| **Firehose** | N/A | Cursor on Kinesis shards | **Delivery stream deleted — cursor lost** |
| **S3 bronze** | Yes | Files already written | **Files kept** |
| **Iceberg silver/gold** | Yes | Glue job bookmarks (optional) | **Tables kept** |

## What survives `demo-down`

**Kept:**
- DynamoDB events (all replayed rows)
- S3 bronze files already delivered by Firehose
- Iceberg tables (after Glue jobs run)
- Lambda function code (just not triggered)
- Glue job definitions

**Destroyed:**
- Kinesis stream
- Firehose delivery stream
- Lambda ↔ DynamoDB Streams connection

## Re-running a demo after `demo-down`

### 1. `demo-up` reconnects streaming

Lambda event source mapping is recreated with `starting_position = LATEST`.

That means:
- **Only new DynamoDB writes** after `demo-up` trigger Lambda
- Old events sitting in DynamoDB are **not** automatically re-streamed

### 2. To reprocess historical data

**Option A — Replay script (recommended for demos)**

```bash
python replay/replay.py --minutes 5 --rate 200 --max-rows 10000
```

Writes to DynamoDB again → Streams → Lambda → Kinesis → Firehose → S3.

Silver layer deduplicates on `event_id`, so re-runs are safe.

**Option B — Change Lambda starting position** (advanced)

Set `starting_position = TRIM_HORIZON` in Terraform to read from the oldest record in the DynamoDB stream (24h window only). Not useful for data older than that.

### 3. Kinesis / Firehose data loss

Any records still in Kinesis when the stream is deleted are **gone**. For a demo pipeline this is acceptable because:
- S3 already has what Firehose flushed
- DynamoDB still has the full event log
- You can replay from DynamoDB via the replay script

## Firehose buffering

Firehose waits up to **60 seconds** or **1 MB** before writing to S3.

Before `demo-down`, either:
- Wait 1–2 minutes after replay finishes, or
- Check S3: `aws s3 ls s3://YOUR_BUCKET/bronze/events/ --recursive`

## Glue batch jobs (silver / gold)

The bronze → silver job reads **all JSON files** under `bronze/events/` and deduplicates on `event_id`.

Re-running the Glue job on the same bronze data is idempotent at the silver layer (same `event_id` → one row).

Glue job bookmarks are not enabled by default in this project — each run re-reads bronze. For a small demo dataset that is fine.

## Recommended demo lifecycle

```
demo-up
  → replay.py
  → wait 2 min (Firehose flush)
  → run-pipeline.ps1 (Glue silver + gold)
  → Athena queries
demo-down
```

S3 and DynamoDB hold your results. Streaming is disposable.

## Mental model

```
Durable:     DynamoDB  +  S3  +  Iceberg
Ephemeral:   Kinesis   +  Firehose  +  stream triggers
```

Treat Kinesis/Firehose as a **temporary pipe**, not a database.
