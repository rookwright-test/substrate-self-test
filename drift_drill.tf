# The drift drill (si-7.7; substrate ADR 0056, approved 2026-12-03). On
# the 1st and 15th, .github/workflows/drift-drill.yml opens a
# [DRIFT DRILL] issue, changes this log group's retention outside
# Terraform, starts the drift check (which must catch it and comment on
# that issue), puts it back, confirms the check finds nothing, and
# closes the issue. The log group stays empty. The role can do exactly
# one thing, on this log group only.
#
# Not an SSM parameter (the first version, 2026-12-03): the drift
# check's role may never read a parameter's value (drift.tf,
# NoSecretValues), so its plan failed on one. Both retention periods
# (365 normally, 400 in a drill) are at least a year.
resource "aws_cloudwatch_log_group" "drift_drill" {
  name              = "/substrate-self-test/drift-drill"
  retention_in_days = 365
}

resource "aws_iam_role" "drift_drill" {
  name = "substrate-drift-drill"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = local.github_main_subjects
        }
      }
    }]
  })
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "drift_drill" {
  name = "change-the-drill-log-group"
  role = aws_iam_role.drift_drill.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:PutRetentionPolicy"]
      Resource = "${aws_cloudwatch_log_group.drift_drill.arn}:*"
    }]
  })
}
