# Step Functions: run the right bronze Glue job when a raw manifest arrives.

data "aws_region" "orchestration" {}

data "aws_iam_policy_document" "sfn_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "sfn_bronze" {
  name               = "${local.name}-sfn-bronze"
  assume_role_policy = data.aws_iam_policy_document.sfn_trust.json
}

data "aws_iam_policy_document" "sfn_bronze_perms" {
  statement {
    sid = "RunBronzeJobs"
    actions = [
      "glue:StartJobRun",
      "glue:GetJobRun",
      "glue:GetJobRuns",
      "glue:BatchStopJobRun",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.orchestration.region}:${data.aws_caller_identity.current.account_id}:job/${local.name}-bronze-*",
    ]
  }
}

resource "aws_iam_role_policy" "sfn_bronze" {
  name   = "run-bronze-jobs"
  role   = aws_iam_role.sfn_bronze.id
  policy = data.aws_iam_policy_document.sfn_bronze_perms.json
}

resource "aws_sfn_state_machine" "bronze" {
  name     = "${local.name}-bronze-on-arrival"
  role_arn = aws_iam_role.sfn_bronze.arn

  definition = jsonencode({
    Comment = "Start the bronze Glue job for the table named in the manifest path."
    StartAt = "ParseTable"
    States = {
      ParseTable = {
        Type = "Pass"
        Parameters = {
          "table.$" = "States.ArrayGetItem(States.StringSplit($.detail.object.key, '/'), 0)"
        }
        ResultPath = "$.parsed"
        Next       = "RunBronzeJob"
      }
      RunBronzeJob = {
        Type     = "Task"
        Resource = "arn:aws:states:::glue:startJobRun.sync"
        Parameters = {
          "JobName.$" = "States.Format('${local.name}-bronze-{}', $.parsed.table)"
        }
        Retry = [{
          ErrorEquals     = ["Glue.ConcurrentRunsExceededException"]
          IntervalSeconds = 60
          MaxAttempts     = 10
          BackoffRate     = 1.5
        }]
        End = true
      }
    }
  })
}