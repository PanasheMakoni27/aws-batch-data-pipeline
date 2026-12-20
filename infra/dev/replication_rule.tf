# Raw-data replication, step 2: the role and the replication rule.
data "aws_iam_policy_document" "replication_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "replication" {
  name               = "dev-pipeline-s3-replication"
  assume_role_policy = data.aws_iam_policy_document.replication_trust.json
}

data "aws_iam_policy_document" "replication_perms" {
  statement {
    sid       = "ReadSourceBucket"
    actions   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
    resources = [aws_s3_bucket.layer["raw"].arn]
  }

  statement {
    sid = "ReadSourceObjects"
    actions = [
      "s3:GetObjectVersionForReplication",
      "s3:GetObjectVersionAcl",
      "s3:GetObjectVersionTagging",
    ]
    resources = ["${aws_s3_bucket.layer["raw"].arn}/*"]
  }

  statement {
    sid       = "WriteReplica"
    actions   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
    resources = ["${aws_s3_bucket.raw_replica.arn}/*"]
  }

  statement {
    sid       = "DecryptWithSourceKey"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.data.arn]

    condition {
      test     = "StringLike"
      variable = "kms:ViaService"
      values   = ["s3.us-east-1.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:s3:arn"
      values = [
        aws_s3_bucket.layer["raw"].arn,
        "${aws_s3_bucket.layer["raw"].arn}/*",
      ]
    }
  }

  statement {
    sid       = "EncryptWithReplicaKey"
    actions   = ["kms:Encrypt", "kms:GenerateDataKey"]
    resources = [aws_kms_key.replica.arn]

    condition {
      test     = "StringLike"
      variable = "kms:ViaService"
      values   = ["s3.us-west-2.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:s3:arn"
      values = [
        aws_s3_bucket.raw_replica.arn,
        "${aws_s3_bucket.raw_replica.arn}/*",
      ]
    }
  }
}

resource "aws_iam_role_policy" "replication" {
  name   = "replication-permissions"
  role   = aws_iam_role.replication.id
  policy = data.aws_iam_policy_document.replication_perms.json
}

resource "aws_s3_bucket_replication_configuration" "raw" {
  bucket = aws_s3_bucket.layer["raw"].id
  role   = aws_iam_role.replication.arn

  rule {
    id     = "raw-to-us-west-2"
    status = "Enabled"

    filter {}

    delete_marker_replication {
      status = "Disabled"
    }

    source_selection_criteria {
      sse_kms_encrypted_objects {
        status = "Enabled"
      }
    }

    destination {
      bucket        = aws_s3_bucket.raw_replica.arn
      storage_class = "STANDARD"

      encryption_configuration {
        replica_kms_key_id = aws_kms_key.replica.arn
      }
    }
  }

  depends_on = [
    aws_s3_bucket_versioning.layer,
    aws_s3_bucket_versioning.raw_replica,
    aws_iam_role_policy.replication,
  ]
}