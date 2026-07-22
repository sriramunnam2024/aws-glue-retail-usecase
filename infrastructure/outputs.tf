output "s3_bucket" {
  value = aws_s3_bucket.data_lake.id
}

output "dynamodb_table" {
  value = aws_dynamodb_table.events.name
}

output "kinesis_stream" {
  value = var.enable_streaming_stack ? aws_kinesis_stream.events[0].name : null
}

output "firehose_stream" {
  value = var.enable_streaming_stack ? aws_kinesis_firehose_delivery_stream.bronze[0].name : null
}

output "lambda_function" {
  value = aws_lambda_function.enrich.function_name
}

output "glue_job_bronze_to_silver" {
  value = aws_glue_job.bronze_to_silver.name
}

output "glue_job_silver_to_gold" {
  value = aws_glue_job.silver_to_gold.name
}

output "warehouse_path" {
  value = local.warehouse_path
}

output "bronze_path" {
  value = "s3://${aws_s3_bucket.data_lake.id}/${local.bronze_prefix}"
}
