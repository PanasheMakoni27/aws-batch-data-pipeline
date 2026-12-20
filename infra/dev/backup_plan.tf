# AWS Backup: daily plan for the raw bucket, with a cross-region copy.

resource "aws_backup_plan" "raw" {
  name = "${local.name}-raw-daily"

  rule {
    rule_name         = "daily-0200-utc"
    target_vault_name = aws_backup_vault.primary.name
    schedule          = "cron(0 2 * * ? *)"
    start_window      = 60
    completion_window = 360

    lifecycle {
      delete_after = 35
    }

    copy_action {
      destination_vault_arn = aws_backup_vault.replica.arn
      lifecycle {
        delete_after = 35
      }
    }
  }
}

resource "aws_backup_selection" "raw" {
  name         = "raw-bucket"
  plan_id      = aws_backup_plan.raw.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = [aws_s3_bucket.layer["raw"].arn]
}