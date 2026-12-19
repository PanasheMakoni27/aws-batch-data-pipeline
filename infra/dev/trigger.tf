# Raw bucket announces object events to EventBridge, so new files can start the pipeline.

resource "aws_s3_bucket_notification" "raw" {
  bucket      = aws_s3_bucket.layer["raw"].id
  eventbridge = true
}