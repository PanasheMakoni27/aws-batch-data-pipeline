# Raw-data replication, step 1: the destination in a second region (us-west-2).
# Copy the profile and default_tags settings from the provider block in
# providers.tf if they differ from the ones below.
provider "aws" {
  alias   = "replica"
  region  = "us-west-2"
  profile = "dev-tf"
}

resource "aws_kms_key" "replica" {
  provider                = aws.replica
  description             = "Key for the raw-data replica (us-west-2)"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "replica" {
  provider      = aws.replica
  name          = "alias/dev-pipeline-data-replica"
  target_key_id = aws_kms_key.replica.key_id
}

resource "aws_s3_bucket" "raw_replica" {
  provider = aws.replica
  bucket   = "${aws_s3_bucket.layer["raw"].id}-replica"
}

resource "aws_s3_bucket_versioning" "raw_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.raw_replica.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "raw_replica" {
  provider = aws.replica
  bucket   = aws_s3_bucket.raw_replica.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.replica.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "raw_replica" {
  provider                = aws.replica
  bucket                  = aws_s3_bucket.raw_replica.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "raw_replica_tls" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.raw_replica.arn, "${aws_s3_bucket.raw_replica.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "raw_replica" {
  provider   = aws.replica
  bucket     = aws_s3_bucket.raw_replica.id
  policy     = data.aws_iam_policy_document.raw_replica_tls.json
  depends_on = [aws_s3_bucket_public_access_block.raw_replica]
}

resource "aws_s3_bucket_lifecycle_configuration" "raw_replica" {
  provider   = aws.replica
  bucket     = aws_s3_bucket.raw_replica.id
  depends_on = [aws_s3_bucket_versioning.raw_replica]

  rule {
    id     = "archive-replica"
    status = "Enabled"
    filter {}

    transition {
      days          = 30
      storage_class = "GLACIER_IR"
    }
    transition {
      days          = 180
      storage_class = "DEEP_ARCHIVE"
    }
    expiration {
      days = 2555
    }
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}