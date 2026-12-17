# The Security Hub standards each Region runs: the two that
# enable_default_standards turned on when Security Hub was enabled
# (live.tf, west.tf), brought into Terraform on 2026-12-14. AWS Config
# began recording standards subscriptions as resources around 2026-12-12,
# and the nightly inventory then reported them as outside Terraform
# (incident #183). Managed here, turning a standard off is a reviewed
# change and Terraform puts back one turned off by hand.
#
# Importing changes nothing in AWS and costs nothing.

locals {
  securityhub_standards = {
    fsbp   = "arn:aws:securityhub:REGION::standards/aws-foundational-security-best-practices/v/1.0.0"
    cis1_2 = "arn:aws:securityhub:::ruleset/cis-aws-foundations-benchmark/v/1.2.0"
  }
  securityhub_subscriptions = {
    fsbp   = "subscription/aws-foundational-security-best-practices/v/1.0.0"
    cis1_2 = "subscription/cis-aws-foundations-benchmark/v/1.2.0"
  }
}

resource "aws_securityhub_standards_subscription" "main" {
  for_each      = local.securityhub_standards
  standards_arn = replace(each.value, "REGION", "us-east-2")
  depends_on    = [aws_securityhub_account.main]
}

resource "aws_securityhub_standards_subscription" "west" {
  for_each      = local.securityhub_standards
  provider      = aws.west
  standards_arn = replace(each.value, "REGION", "us-west-2")
  depends_on    = [aws_securityhub_account.west]
}

import {
  for_each = local.securityhub_subscriptions
  to       = aws_securityhub_standards_subscription.main[each.key]
  id       = "arn:aws:securityhub:us-east-2:${data.aws_caller_identity.current.account_id}:${each.value}"
}

import {
  for_each = local.securityhub_subscriptions
  to       = aws_securityhub_standards_subscription.west[each.key]
  id       = "arn:aws:securityhub:us-west-2:${data.aws_caller_identity.current.account_id}:${each.value}"
}
