"""
Glue batch job: silver.events -> gold aggregates

Iceberg Spark config is set via Glue job --conf arguments (see infrastructure/main.tf).
"""

import sys

from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from pyspark.sql import functions as F

args = getResolvedOptions(
    sys.argv,
    ["JOB_NAME", "silver_database", "gold_database"],
)

sc = SparkContext()
glue_context = GlueContext(sc)
spark = glue_context.spark_session
job = Job(glue_context)
job.init(args["JOB_NAME"], args)

silver_table = f"glue_catalog.{args['silver_database']}.events"
silver_df = spark.table(silver_table)

daily_revenue = (
    silver_df.groupBy("event_date", "country")
    .agg(
        F.sum("line_total").alias("revenue"),
        F.sum("quantity").alias("units_sold"),
        F.countDistinct("invoice_no").alias("order_count"),
    )
)

top_products = (
    silver_df.groupBy("stock_code", "description")
    .agg(
        F.sum("line_total").alias("revenue"),
        F.sum("quantity").alias("units_sold"),
    )
    .orderBy(F.desc("revenue"))
)

daily_revenue.writeTo(f"glue_catalog.{args['gold_database']}.daily_revenue").createOrReplace()
top_products.writeTo(f"glue_catalog.{args['gold_database']}.top_products").createOrReplace()

job.commit()
