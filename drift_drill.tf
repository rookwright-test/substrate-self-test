# The drift drill (si-7.7; substrate ADR 0056, approved 2026-12-03). On
# the 1st and 15th, .github/workflows/drift-drill.yml opens a
# [DRIFT DRILL] issue, changes this parameter outside Terraform, starts
# the drift check (which must catch it and comment on that issue), puts
# the value back, confirms the check finds nothing, and closes the issue.
# Nothing reads the parameter. The role can do exactly two things, on
# this parameter only.
resource "aws_ssm_parameter" "drift_drill" {
  name        = "/substrate-self-test/drift-drill"
  description = "Changed and restored by the drift drill (substrate ADR 0056). Nothing reads it."
  type        = "String"
  value       = "baseline"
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
  name = "change-the-drill-parameter"
  role = aws_iam_role.drift_drill.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameter", "ssm:PutParameter"]
      Resource = aws_ssm_parameter.drift_drill.arn
    }]
  })
}
