"""
Glue batch job: bronze (Firehose JSON.gz) -> Iceberg silver.events

Firehose may write many JSON objects on one line without newlines.
We split on }{ boundaries before parsing.
"""

import sys

from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from pyspark.sql import functions as F

REQUIRED = ["JOB_NAME", "bronze_path", "silver_database", "silver_table"]
if "--" + "enable_bookmark" in sys.argv:
    REQUIRED.append("enable_bookmark")

args = getResolvedOptions(sys.argv, REQUIRED)

sc = SparkContext()
glue_context = GlueContext(sc)
spark = glue_context.spark_session
job = Job(glue_context)
job.init(args["JOB_NAME"], args)

bronze_text = spark.read.text(args["bronze_path"])

bronze_json_lines = bronze_text.select(
    F.explode(F.split(F.col("value"), r"(?<=\})(?=\{)")).alias("json_line")
).filter(F.col("json_line").isNotNull() & (F.length("json_line") > 2))

sample_rows = bronze_json_lines.limit(1).collect()
if not sample_rows:
    raise RuntimeError(f"No bronze records found under {args['bronze_path']}")

sample_json = sample_rows[0]["json_line"]
json_schema = spark.read.json(spark.sparkContext.parallelize([sample_json])).schema

bronze_df = bronze_json_lines.select(
    F.from_json(F.col("json_line"), json_schema).alias("rec")
).select("rec.*")

silver_df = (
    bronze_df
    .withColumn("event_id", F.col("event_id"))
    .withColumn("invoice_no", F.col("invoice_no"))
    .withColumn("stock_code", F.col("stock_code"))
    .withColumn("description", F.col("description"))
    .withColumn("quantity", F.col("quantity").cast("int"))
    .withColumn("unit_price", F.col("unit_price").cast("double"))
    .withColumn("line_total", F.col("line_total").cast("double"))
    .withColumn("customer_id", F.col("customer_id").cast("string"))
    .withColumn("country", F.col("country"))
    .withColumn("invoice_date", F.to_timestamp("invoice_date"))
    .withColumn("event_date", F.to_date("invoice_date"))
    .withColumn("ingested_at", F.to_timestamp("ingested_at"))
    .dropDuplicates(["event_id"])
    .repartition("event_date")
    .sortWithinPartitions("event_date")
)

target = f"glue_catalog.{args['silver_database']}.{args['silver_table']}"

(
    silver_df.writeTo(target)
    .tableProperty("format-version", "2")
    .partitionedBy("event_date")
    .createOrReplace()
)

job.commit()
