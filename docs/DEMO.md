# Demo runbook

Step-by-step guide for running a live demo (~20 minutes). Suitable for interviews and portfolio walkthroughs.

## Before the demo

- [ ] AWS CLI configured (`aws sts get-caller-identity` works)
- [ ] Terraform applied once (`infrastructure/`)
- [ ] Online Retail dataset in `data/online_retail.xlsx` (or `.csv`)
- [ ] `.env` filled from `.env.example`
- [ ] Athena workgroup and query result location configured

## Demo script (talk track)

> "I built an on-demand retail lakehouse. Instead of paying for 24/7 Glue Streaming, I ingest with Firehose and transform with batch Glue jobs — same medallion pattern, ~95% cheaper for demos."

1. Show architecture diagram (README or draw on whiteboard)
2. Run replay → show DynamoDB item count increasing
3. Show Lambda CloudWatch logs / Kinesis incoming records
4. Show bronze files landing in S3
5. Trigger Glue jobs → show job runs in console
6. Run Athena queries from `sql/demo_queries.sql`
7. Mention teardown: `demo-down.ps1` to avoid idle Kinesis charges

## Commands

### 1. Start billable streaming resources

```powershell
.\scripts\demo-up.ps1
```

Creates or enables: Kinesis stream, Firehose delivery stream, DynamoDB stream trigger on Lambda.

### 2. Replay events

```powershell
# ~60k events in 5 minutes at rate 200/sec
python replay\replay.py --minutes 5 --rate 200

# Full dataset (~541k rows) at moderate speed
python replay\replay.py --minutes 30 --rate 300
```

### 3. Wait for Firehose flush

Firehose buffers up to **60 seconds** or **1 MB** before writing to S3. Check:

```powershell
aws s3 ls s3://YOUR_BUCKET/bronze/events/ --recursive --region eu-west-1
```

See [CHECKPOINTING.md](CHECKPOINTING.md) for what survives `demo-down`.

### 4. Run Glue transforms

```powershell
.\scripts\run-pipeline.ps1
```

Or individually:

```powershell
aws glue start-job-run --job-name bronze-to-silver
aws glue start-job-run --job-name silver-to-gold
```

### 5. Athena demo queries

Open `sql/demo_queries.sql` in Athena. Recommended order:

1. Row count in silver
2. Daily revenue (gold)
3. Top 10 products by revenue

### 6. Tear down (after demo)

```powershell
.\scripts\demo-down.ps1
```

Keeps S3 data and Glue catalog; removes Kinesis and Firehose to stop hourly charges.

## Troubleshooting

| Symptom | Check |
|---------|-------|
| No Lambda invocations | DynamoDB stream enabled? Event source mapping active? |
| Kinesis empty | Lambda IAM `kinesis:PutRecords`? DLQ for errors? |
| No S3 files | Firehose error logs in CloudWatch; Kinesis source ARN correct? |
| Glue job fails | Job role S3 + Glue catalog permissions; bronze path exists? |
| Athena returns 0 rows | Run silver/gold jobs first; check partition filters |

## Estimated demo cost

~$0.50–2.00 per session (mostly Glue DPU-minutes and Athena scans).
