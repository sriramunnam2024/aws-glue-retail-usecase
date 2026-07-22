data "aws_caller_identity" "current" {}

locals {
  name_prefix    = var.project_name
  scripts_bucket = var.glue_scripts_bucket != "" ? var.glue_scripts_bucket : aws_s3_bucket.data_lake.id
  bronze_prefix  = "bronze/events/"
  warehouse_path = "s3://${aws_s3_bucket.data_lake.id}/warehouse/"
  iceberg_conf   = "spark.sql.extensions=org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions --conf spark.sql.catalog.glue_catalog=org.apache.iceberg.spark.SparkCatalog --conf spark.sql.catalog.glue_catalog.catalog-impl=org.apache.iceberg.aws.glue.GlueCatalog --conf spark.sql.catalog.glue_catalog.warehouse=${local.warehouse_path} --conf spark.sql.catalog.glue_catalog.io-impl=org.apache.iceberg.aws.s3.S3FileIO"
}

# --- S3 data lake ---

resource "aws_s3_bucket" "data_lake" {
  bucket = var.s3_bucket_name
}

resource "aws_s3_bucket_versioning" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_object" "glue_scripts" {
  for_each = fileset("${path.module}/../glue", "*.py")

  bucket = aws_s3_bucket.data_lake.id
  key    = "glue-scripts/${each.value}"
  source = "${path.module}/../glue/${each.value}"
  etag   = filemd5("${path.module}/../glue/${each.value}")
}

# --- DynamoDB events table ---

resource "aws_dynamodb_table" "events" {
  name         = "${local.name_prefix}-events"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "event_id"
  range_key    = "event_sk"

  attribute {
    name = "event_id"
    type = "S"
  }

  attribute {
    name = "event_sk"
    type = "S"
  }

  stream_enabled   = true
  stream_view_type = "NEW_IMAGE"

  ttl {
    attribute_name = "ttl"
    enabled        = true
  }
}

# --- Kinesis (optional — destroy between demos) ---

resource "aws_kinesis_stream" "events" {
  count = var.enable_streaming_stack ? 1 : 0

  name             = "${local.name_prefix}-events"
  stream_mode_details {
    stream_mode = "ON_DEMAND"
  }
  retention_period = 24
}

# --- IAM: Lambda ---

resource "aws_iam_role" "lambda_enrich" {
  name = "${local.name_prefix}-lambda-enrich"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "lambda_enrich" {
  name = "${local.name_prefix}-lambda-enrich"
  role = aws_iam_role.lambda_enrich.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect   = "Allow"
        Action   = ["kinesis:PutRecords", "kinesis:PutRecord"]
        Resource = var.enable_streaming_stack ? aws_kinesis_stream.events[0].arn : "*"
      },
      {
        Effect = "Allow"
        Action = [
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:DescribeStream",
          "dynamodb:ListStreams"
        ]
        Resource = "${aws_dynamodb_table.events.arn}/stream/*"
      }
    ]
  })
}

data "archive_file" "lambda_enrich" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/enrich"
  output_path = "${path.module}/.terraform/lambda_enrich.zip"
}

resource "aws_lambda_function" "enrich" {
  function_name = "${local.name_prefix}-enrich"
  role          = aws_iam_role.lambda_enrich.arn
  handler       = "handler.handler"
  runtime       = "python3.12"
  timeout       = 60
  memory_size   = 256

  filename         = data.archive_file.lambda_enrich.output_path
  source_code_hash = data.archive_file.lambda_enrich.output_base64sha256

  environment {
    variables = {
      KINESIS_STREAM = var.enable_streaming_stack ? aws_kinesis_stream.events[0].name : ""
    }
  }
}

resource "aws_lambda_event_source_mapping" "dynamodb_stream" {
  count = var.enable_streaming_stack ? 1 : 0

  event_source_arn  = aws_dynamodb_table.events.stream_arn
  function_name     = aws_lambda_function.enrich.arn
  starting_position = "LATEST"
  batch_size        = 100
}

# --- Glue catalog databases ---

resource "aws_glue_catalog_database" "silver" {
  name = "retail_lakehouse"
}

# --- Glue IAM role ---

resource "aws_iam_role" "glue_etl" {
  name = "${local.name_prefix}-glue-etl"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "glue.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "glue_service" {
  role       = aws_iam_role.glue_etl.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_iam_role_policy" "glue_s3" {
  name = "${local.name_prefix}-glue-s3"
  role = aws_iam_role.glue_etl.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
      Resource = [
        aws_s3_bucket.data_lake.arn,
        "${aws_s3_bucket.data_lake.arn}/*"
      ]
    }]
  })
}

# --- Glue jobs ---

resource "aws_glue_job" "bronze_to_silver" {
  name     = "bronze-to-silver"
  role_arn = aws_iam_role.glue_etl.arn

  glue_version      = "4.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  timeout           = 30

  command {
    script_location = "s3://${aws_s3_bucket.data_lake.id}/glue-scripts/bronze_to_silver.py"
    python_version  = "3"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--enable-metrics"                   = "true"
    "--enable-continuous-cloudwatch-log" = "true"
    "--bronze_path"                      = "s3://${aws_s3_bucket.data_lake.id}/${local.bronze_prefix}"
    "--silver_database"                  = aws_glue_catalog_database.silver.name
    "--silver_table"                     = "events"
    "--datalake-formats"                 = "iceberg"
    "--conf"                             = local.iceberg_conf
  }
}

resource "aws_glue_job" "silver_to_gold" {
  name     = "silver-to-gold"
  role_arn = aws_iam_role.glue_etl.arn

  glue_version      = "4.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  timeout           = 30

  command {
    script_location = "s3://${aws_s3_bucket.data_lake.id}/glue-scripts/silver_to_gold.py"
    python_version  = "3"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--enable-metrics"                   = "true"
    "--enable-continuous-cloudwatch-log" = "true"
    "--silver_database"                  = aws_glue_catalog_database.silver.name
    "--gold_database"                    = aws_glue_catalog_database.silver.name
    "--datalake-formats"                 = "iceberg"
    "--conf"                             = local.iceberg_conf
  }
}

# NOTE: Firehose is defined in firehose.tf and tied to enable_streaming_stack.
