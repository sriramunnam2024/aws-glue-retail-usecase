# Replay script

Writes UCI Online Retail rows to DynamoDB as simulated real-time events.

## Get the dataset

1. Download from [UCI ML Repository](https://archive.ics.uci.edu/ml/datasets/online+retail) — **Excel (.xlsx) is fine**.
2. Copy into `data/` and rename to `online_retail.xlsx` (avoids spaces in the path).

```bash
mkdir -p data
cp "/c/Users/you/Downloads/Online Retail.xlsx" data/online_retail.xlsx
```

CSV also works if you prefer: save as `data/online_retail.csv`.

Expected columns: `InvoiceNo`, `StockCode`, `Description`, `Quantity`, `InvoiceDate`, `UnitPrice`, `CustomerID`, `Country`

## Usage

```powershell
pip install -r ..\requirements.txt
python replay.py --minutes 5 --rate 200
python replay.py --max-rows 10000 --rate 100
python replay.py --skip 20000 --minutes 2 --rate 100 --max-rows 5000
python replay.py --dry-run
```

## Options

| Flag | Default | Description |
|------|---------|-------------|
| `--minutes` | 5 | Stop after N minutes |
| `--rate` | 200 | Events per second (approximate) |
| `--max-rows` | all | Cap rows replayed (after `--skip`) |
| `--skip` | 0 | Skip first N rows (use silver count for next batch) |
| `--table` | from env | DynamoDB table name |
| `--csv` | from env | Path to CSV file |
| `--dry-run` | off | Print sample events without writing |
