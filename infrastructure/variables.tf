variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "eu-west-1"
}

variable "project_name" {
  description = "Prefix for resource names"
  type        = string
  default     = "retail-lakehouse"
}

variable "environment" {
  description = "Environment tag (dev, demo)"
  type        = string
  default     = "demo"
}

variable "s3_bucket_name" {
  description = "Globally unique S3 bucket for the data lake"
  type        = string
}

variable "enable_streaming_stack" {
  description = "Create Kinesis + Firehose (set false to save cost when not demoing)"
  type        = bool
  default     = true
}

variable "glue_scripts_bucket" {
  description = "S3 bucket for Glue job scripts (defaults to data lake bucket)"
  type        = string
  default     = ""
}
