# aws-glue-retail-usecase

On-demand retail event pipeline for learning AWS Glue, Iceberg, and lakehouse patterns. Replays the public [UCI Online Retail](https://archive.ics.uci.edu/ml/datasets/online+retail) dataset through DynamoDB Streams → Lambda → Kinesis → Firehose → S3, then transforms data with **batch Glue jobs** into Iceberg silver and gold tables queryable in Athena.

Designed for **occasional demos**, not 24/7 streaming. Tear down billable resources between runs to keep idle cost near zero.

## Architecture

```
replay.py (manual)
      ↓
DynamoDB (events)
      ↓
DynamoDB Streams
      ↓
Lambda (enrich)
      ↓
Kinesis Data Stream
      ↓
Firehose → S3 bronze (Parquet)
      ↓
Glue batch: bronze → silver → gold (Iceberg)
      ↓
Athena / Glue Catalog
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for design decisions and [docs/DEMO.md](docs/DEMO.md) for the recruiter demo runbook.

## Why batch Glue instead of Glue Streaming?

Glue Streaming bills continuously while the job runs (~$160–650/month at minimum scale). For learning and occasional demos, **Firehose for ingest + manual Glue batch jobs** delivers the same medallion outcome at roughly **$0.50–2 per demo session**.

## Prerequisites

- AWS account with admin or scoped IAM for DynamoDB, Lambda, Kinesis, Firehose, Glue, S3, Athena
- AWS CLI v2 configured (`aws configure` or `AWS_PROFILE`)
- Python 3.11+
- Terraform 1.5+ (optional, for infrastructure)
- Online Retail dataset (.xlsx or .csv — see [replay/README.md](replay/README.md))

## Quick start

```powershell
# 1. Copy config
cp .env.example .env
# Edit .env with your region, bucket name, etc.

# 2. Deploy infrastructure (first time)
cd infrastructure
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars — no secrets, just names and region
terraform init && terraform apply

# 3. Run a demo session
cd ..
.\scripts\demo-up.ps1
python replay\replay.py --minutes 5 --rate 200
.\scripts\run-pipeline.ps1
# Query with sql/demo_queries.sql in Athena

# 4. Tear down billable resources (optional, saves ~$29/mo from idle Kinesis)
.\scripts\demo-down.ps1
```

## Project layout

| Path | Purpose |
|------|---------|
| `replay/` | Replay script → DynamoDB |
| `lambda/enrich/` | Stream processor → Kinesis |
| `glue/` | Batch PySpark jobs (bronze→silver, silver→gold) |
| `sql/` | Iceberg DDL and demo Athena queries |
| `infrastructure/` | Terraform for AWS resources |
| `scripts/` | Demo lifecycle helpers |
| `docs/` | Architecture notes and demo runbook |

## Cost (learning / demo)

| Scenario | Approx. cost |
|----------|--------------|
| One 15-min demo session | $0.50–2.00 |
| Idle (S3 + catalog only, Kinesis destroyed) | $0–2/month |
| Kinesis left running 24/7 | +~$29/month |

Set an AWS Budget alert at $10–25.

## Security

- No credentials in this repo
- Use `.env` / `terraform.tfvars` locally (both gitignored)
- Sample data only; no PII beyond what is in the public UCI dataset

## License

MIT — dataset courtesy of UCI ML Repository.
