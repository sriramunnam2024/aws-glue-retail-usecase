-- Silver layer: created by Glue job bronze_to_silver.py
-- Iceberg table: retail_lakehouse.events
-- Partitioned by event_date

-- After first Glue run, verify in Athena:
-- SELECT COUNT(*) FROM retail_lakehouse.events;
