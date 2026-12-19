# EventBridge: when a manifest lands in raw, start the bronze state machine.

data "aws_iam_policy_document" "events_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "events_start_bronze" {
  name               = "${local.name}-events-start-bronze"
  assume_role_policy = data.aws_iam_policy_document.events_trust.json
}

data "aws_iam_policy_document" "events_start_bronze_perms" {
  statement {
    sid       = "StartBronzeStateMachine"
    actions   = ["states:StartExecution"]
    resources = [aws_sfn_state_machine.bronze.arn]
  }
}

resource "aws_iam_role_policy" "events_start_bronze" {
  name   = "start-bronze-state-machine"
  role   = aws_iam_role.events_start_bronze.id
  policy = data.aws_iam_policy_document.events_start_bronze_perms.json
}

resource "aws_cloudwatch_event_rule" "raw_manifest" {
  name        = "${local.name}-raw-manifest-arrived"
  description = "A batch manifest landed in the raw bucket."

  event_pattern = jsonencode({
    source        = ["aws.s3"]
    "detail-type" = ["Object Created"]
    detail = {
      bucket = { name = [aws_s3_bucket.layer["raw"].id] }
      object = { key = [{ suffix = "_manifest.json" }] }
    }
  })
}

resource "aws_cloudwatch_event_target" "raw_manifest_to_bronze" {
  rule     = aws_cloudwatch_event_rule.raw_manifest.name
  arn      = aws_sfn_state_machine.bronze.arn
  role_arn = aws_iam_role.events_start_bronze.arn
}