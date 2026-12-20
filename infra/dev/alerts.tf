resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

data "archive_file" "failure_notifier" {
  type        = "zip"
  source_file = "${path.module}/../../lambdas/failure_notifier.py"
  output_path = "${path.module}/failure_notifier.zip"
}

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "failure_notifier" {
  name               = "${local.name}-failure-notifier"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

data "aws_iam_policy_document" "failure_notifier" {
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]
  }
  statement {
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${data.aws_caller_identity.current.account_id}:*"]
  }
}

resource "aws_iam_role_policy" "failure_notifier" {
  name   = "failure-notifier-permissions"
  role   = aws_iam_role.failure_notifier.id
  policy = data.aws_iam_policy_document.failure_notifier.json
}

resource "aws_lambda_function" "failure_notifier" {
  function_name    = "${local.name}-failure-notifier"
  role             = aws_iam_role.failure_notifier.arn
  runtime          = "python3.12"
  handler          = "failure_notifier.handler"
  filename         = data.archive_file.failure_notifier.output_path
  source_code_hash = data.archive_file.failure_notifier.output_base64sha256
  timeout          = 10

  environment {
    variables = {
      TOPIC_ARN = aws_sns_topic.alerts.arn
    }
  }
}

resource "aws_cloudwatch_event_rule" "glue_failed" {
  name = "${local.name}-glue-job-failed"
  event_pattern = jsonencode({
    source        = ["aws.glue"]
    "detail-type" = ["Glue Job State Change"]
    detail = {
      state   = ["FAILED", "TIMEOUT"]
      jobName = [{ prefix = "dev-pipeline-" }]
    }
  })
}

resource "aws_cloudwatch_event_target" "glue_failed" {
  rule = aws_cloudwatch_event_rule.glue_failed.name
  arn  = aws_lambda_function.failure_notifier.arn
}

resource "aws_lambda_permission" "events" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.failure_notifier.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.glue_failed.arn
}

data "aws_cloudwatch_event_bus" "default" {
  name = "default"
}

resource "aws_cloudwatch_event_archive" "glue_jobs" {
  name             = "${local.name}-glue-events"
  event_source_arn = data.aws_cloudwatch_event_bus.default.arn
  retention_days   = 14

  event_pattern = jsonencode({
    source        = ["aws.glue"]
    "detail-type" = ["Glue Job State Change"]
    detail = {
      jobName = [{ prefix = "${local.name}-" }]
    }
  })
}
