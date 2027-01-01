# Live test resources for substrate's AWS collectors (approved
# 2026-10-06). Each one gives a collector real data to read: good
# configurations that should pass, and app_logs (main.tf) staying
# deliberately weak. All read by substrate with read-only access; this
# file is the only thing that creates them.

# --- sc-8: app_data accepts only TLS connections. ---
resource "aws_s3_bucket_policy" "app_data_tls_only" {
  bucket = aws_s3_bucket.app_data.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.app_data.arn, "${aws_s3_bucket.app_data.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.app_data]
}

# --- sc-12: a customer-managed KMS key with rotation on. ---
resource "aws_kms_key" "app" {
  description             = "substrate self-test key"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "app" {
  name          = "alias/substrate-self-test"
  target_key_id = aws_kms_key.app.key_id
}

# --- Audit logging: a bucket for CloudTrail and AWS Config. ---
resource "aws_s3_bucket" "audit" {
  bucket        = "substrate-self-test-audit-${local.suffix}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "audit" {
  bucket = aws_s3_bucket.audit.id
  versioning_configuration { status = "Enabled" }
}

# --- sc-13 (2026-10-23): the audit logs are encrypted under a customer
# managed KMS key, so they are protected by KMS's validated HSMs (FIPS
# 140-3 certificate #4884) rather than S3's own encryption (SSE-S3),
# whose module AWS doesn't name. A customer managed key because
# CloudTrail and Config write as AWS services, which AWS's managed
# aws/s3 key doesn't allow. The statements are AWS's documented ones:
# CloudTrail's for trail log encryption, limited to this trail, and
# Config's for delivery-channel encryption, limited to this account.
# Readers (the administrator) are allowed through IAM. ---
resource "aws_kms_key" "audit" {
  description             = "substrate self-test audit logs (CloudTrail, Config)"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableIAMUserPermissions"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.suffix}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowCloudTrailEncryptLogs"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:GenerateDataKey*"
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceArn" = local.trail_arn }
          StringLike   = { "kms:EncryptionContext:aws:cloudtrail:arn" = "arn:aws:cloudtrail:*:${local.suffix}:trail/*" }
        }
      },
      {
        Sid       = "AllowCloudTrailAccess"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:DescribeKey"
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceArn" = local.trail_arn } }
      },
      {
        Sid       = "AWSConfigKMSPolicy"
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource  = "*"
        Condition = { StringEquals = { "AWS:SourceAccount" = local.suffix } }
      },
    ]
  })
}

resource "aws_kms_alias" "audit" {
  name          = "alias/substrate-self-test-audit"
  target_key_id = aws_kms_key.audit.key_id
}

locals {
  # Literal, not aws_cloudtrail.main.arn: the trail refers to the key.
  trail_arn = "arn:aws:cloudtrail:us-east-2:${local.suffix}:trail/substrate-self-test"
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.audit.arn
    }
  }
}

resource "aws_s3_bucket_public_access_block" "audit" {
  bucket                  = aws_s3_bucket.audit.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "audit" {
  bucket = aws_s3_bucket.audit.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CloudTrailAclCheck"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = aws_s3_bucket.audit.arn
      },
      {
        Sid       = "CloudTrailWrite"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.audit.arn}/cloudtrail/AWSLogs/${local.suffix}/*"
        Condition = { StringEquals = { "s3:x-amz-acl" = "bucket-owner-full-control" } }
      },
      {
        Sid       = "ConfigAclCheck"
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = ["s3:GetBucketAcl", "s3:ListBucket"]
        Resource  = aws_s3_bucket.audit.arn
      },
      {
        Sid       = "ConfigWrite"
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.audit.arn}/config/AWSLogs/${local.suffix}/*"
        Condition = { StringEquals = { "s3:x-amz-acl" = "bucket-owner-full-control" } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.audit.arn, "${aws_s3_bucket.audit.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })
  depends_on = [aws_s3_bucket_public_access_block.audit]
}

# --- au-2, au-7, au-9, au-12: a CloudTrail trail with log file
# validation, delivering to CloudWatch Logs. Multi-Region since
# 2026-10-08, so it also records us-west-2, where the database copies
# live (the old account's free plan didn't allow it). ---
resource "aws_cloudwatch_log_group" "trail" {
  name              = "/substrate-self-test/cloudtrail"
  retention_in_days = 30
}

resource "aws_iam_role" "trail_to_logs" {
  name = "substrate-self-test-cloudtrail-logs"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "cloudtrail.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "trail_to_logs" {
  name = "write-log-events"
  role = aws_iam_role.trail_to_logs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.trail.arn}:*"
    }]
  })
}

resource "aws_cloudtrail" "main" {
  name                          = "substrate-self-test"
  s3_bucket_name                = aws_s3_bucket.audit.id
  s3_key_prefix                 = "cloudtrail"
  include_global_service_events = true
  is_multi_region_trail         = true
  enable_log_file_validation    = true
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.trail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.trail_to_logs.arn
  kms_key_id                    = aws_kms_key.audit.arn # sc-13
  depends_on                    = [aws_s3_bucket_policy.audit, aws_iam_role_policy.trail_to_logs]

  # Advanced selectors (2026-10-21) replace the default basic one, which
  # recorded management events only. The first keeps every management
  # event, reads and writes (au-2, au-12; a secret read is one).
  advanced_event_selector {
    name = "Management events"
    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  # ac-6.2: S3 object reads and writes (data events), so substrate can
  # check that no one with security access uses the system's data with
  # a privileged identity. Every bucket but the audit bucket: its writes
  # are CloudTrail's and Config's own deliveries, and recording them
  # would record each delivery of the records of the last. Reading audit
  # logs is a security function anyway (declared in
  # substrate-parameters.yaml). $0.10 per 100,000 events (checked
  # 2026-10-21); the self-test makes a few thousand a month.
  advanced_event_selector {
    name = "S3 object events except the audit bucket"
    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }
    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }
    field_selector {
      field           = "resources.ARN"
      not_starts_with = ["${aws_s3_bucket.audit.arn}/"]
    }
  }

  # au-9, au-6 (2026-11-10): who reads or removes the audit logs
  # themselves. The selector above leaves the audit bucket out because
  # recording its writes would record each delivery of the last; reads,
  # deletes and permission changes never come from CloudTrail or Config,
  # so these two can't loop. This closes the gap Security Hub's S3.9
  # (server access logging) pointed at, without an SSE-S3 log bucket,
  # which would have added an unvalidated crypto use to sc-13 (every
  # bucket is SSE-KMS since #67). Reading audit logs is security work
  # for ac-6.2 (the bucket is in aws_security_buckets).
  advanced_event_selector {
    name = "Audit bucket reads"
    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }
    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }
    field_selector {
      field       = "resources.ARN"
      starts_with = ["${aws_s3_bucket.audit.arn}/"]
    }
    field_selector {
      field  = "readOnly"
      equals = ["true"]
    }
  }

  advanced_event_selector {
    name = "Audit bucket deletes and permission changes"
    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }
    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }
    field_selector {
      field       = "resources.ARN"
      starts_with = ["${aws_s3_bucket.audit.arn}/"]
    }
    field_selector {
      field  = "eventName"
      equals = ["DeleteObject", "DeleteObjects", "PutObjectAcl", "PutObjectRetention", "PutObjectLegalHold"]
    }
  }
}

# --- cm-2.2, cm-6: AWS Config recording all supported resource types. ---
resource "aws_iam_service_linked_role" "config" {
  aws_service_name = "config.amazonaws.com"
}

resource "aws_config_configuration_recorder" "main" {
  name     = "default"
  role_arn = aws_iam_service_linked_role.config.arn
  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "main" {
  name           = "default"
  s3_bucket_name = aws_s3_bucket.audit.id
  s3_key_prefix  = "config"
  s3_kms_key_arn = aws_kms_key.audit.arn # sc-13
  depends_on     = [aws_config_configuration_recorder.main, aws_s3_bucket_policy.audit]
}

resource "aws_config_configuration_recorder_status" "main" {
  name       = aws_config_configuration_recorder.main.name
  is_enabled = true
  depends_on = [aws_config_delivery_channel.main]
}

# The second site's recorder (cm-8.3, pl-9): without it the RDS replica's
# Region has no inventory, so substrate can't check it. Global resources
# (IAM) are recorded once, in us-east-2. Deliveries go to the same audit
# bucket; Config writes across Regions.
resource "aws_config_configuration_recorder" "west" {
  provider = aws.west
  name     = "default"
  role_arn = aws_iam_service_linked_role.config.arn
  recording_group {
    all_supported                 = true
    include_global_resource_types = false
  }
}

resource "aws_config_delivery_channel" "west" {
  provider       = aws.west
  name           = "default"
  s3_bucket_name = aws_s3_bucket.audit.id
  s3_key_prefix  = "config"
  s3_kms_key_arn = aws_kms_key.audit.arn # sc-13
  depends_on     = [aws_config_configuration_recorder.west, aws_s3_bucket_policy.audit]
}

resource "aws_config_configuration_recorder_status" "west" {
  provider   = aws.west
  name       = aws_config_configuration_recorder.west.name
  is_enabled = true
  depends_on = [aws_config_delivery_channel.west]
}

# --- sc-21: Route 53 Resolver DNSSEC validation on the default VPC. ---
data "aws_vpc" "default" {
  default = true
}

resource "aws_route53_resolver_dnssec_config" "default_vpc" {
  resource_id = data.aws_vpc.default.id
}

# --- Substrate's own collection identity: read-only. ---
# A role holding exactly substrate's published read-only policy
# (substrate-readonly-policy.json, a copy of substrate's
# docs/aws-readonly-policy.json - re-copy it when that file changes).
# Only the substrate-admin user can assume it, so collection needs
# no new long-lived keys: the "substrate-collector" profile in
# ~/.aws/config assumes it from the default profile.
resource "aws_iam_policy" "substrate_readonly" {
  name   = "substrate-readonly"
  policy = jsonencode(jsondecode(file("${path.module}/substrate-readonly-policy.json")))
}

resource "aws_iam_role" "substrate_collector" {
  name = "substrate-collector"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/substrate-admin" }
        Action    = "sts:AssumeRole"
      },
      # The post-merge substrate run (cm-4.2): this repository's
      # workflows on main only, by GitHub OIDC (subject as in drift.tf).
      {
        Effect    = "Allow"
        Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = local.github_main_subjects
          }
        }
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "substrate_collector" {
  role       = aws_iam_role.substrate_collector.name
  policy_arn = aws_iam_policy.substrate_readonly.arn
}

# ac-6.2: reading the trail's records, which the read-only policy never
# allows (it reads no log or object contents). Substrate's opt-in
# docs/aws-trail-activity-policy.json, filled in for this trail's log
# group only.
resource "aws_iam_role_policy" "substrate_collector_trail_activity" {
  name = "substrate-trail-activity"
  role = aws_iam_role.substrate_collector.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "SubstrateTrailActivityReadTrailLogGroup"
      Effect   = "Allow"
      Action   = ["logs:FilterLogEvents"]
      Resource = ["${aws_cloudwatch_log_group.trail.arn}:*"]
    }]
  })
}

# --- ca-7: one AWS Config managed rule, so the recorder produces
# continuous compliance results, not just configuration history. Every
# bucket here refuses non-TLS requests, so it should read COMPLIANT. ---
resource "aws_config_config_rule" "s3_tls_only" {
  name = "s3-bucket-ssl-requests-only"
  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_SSL_REQUESTS_ONLY"
  }
  depends_on = [aws_config_configuration_recorder.main]
}

# --- sc-28: one small encrypted EBS volume, unattached. It gives the EBS
# collector a real volume to read; nothing is stored on it. ---
resource "aws_ebs_volume" "encrypted" {
  availability_zone = "us-east-2a"
  size              = 1
  type              = "gp3"
  encrypted         = true
  tags              = { Name = "substrate-self-test-encrypted" }
}

# --- Security services (2026-10-08), possible since the move to an
# account in Rookwright's own organization. GuardDuty with EBS malware
# protection (si-3, si-4, si-4.2, si-4.4, au-6, au-6.1), Inspector EC2
# and ECR scanning (ra-5, si-2.2), and Macie (cm-12.1). With no EC2
# instances or ECR images, Inspector and GuardDuty's malware scans have
# nothing to scan and cost nothing. Security Hub (ca-7) was removed on
# 2027-01-01 to cut cost (issue rookwright/substrate#96). ---
resource "aws_guardduty_detector" "main" {
  enable = true
}

resource "aws_guardduty_detector_feature" "ebs_malware_protection" {
  detector_id = aws_guardduty_detector.main.id
  name        = "EBS_MALWARE_PROTECTION"
  status      = "ENABLED"
}

# Lambda standard scanning (2026-11-10, ra-5, si-2.2), US$0.30 per
# function per month (Inspector pricing page, 2026-11-10). Code scanning
# (a further US$0.60 per function) stays off.
resource "aws_inspector2_enabler" "main" {
  account_ids    = [data.aws_caller_identity.current.account_id]
  resource_types = ["EC2", "ECR", "LAMBDA"]
}

resource "aws_macie2_account" "main" {
  status = "ENABLED"
}

# --- us-west-2. It held the second site (cp-6, cp-6.1, cp-7, cp-7.1):
# the database's replicated backups and a read replica, removed with the
# database on 2027-01-01 to cut cost (issue rookwright/substrate#96).
# Its security monitoring (west.tf) and default-network hardening stay. ---
provider "aws" {
  alias  = "west"
  region = "us-west-2"
}

data "aws_vpc" "default_west" {
  provider = aws.west
  default  = true
}

# --- cm-7.1: least functionality. Each default VPC's default security
# group came with one rule allowing all traffic between its members.
# Nothing uses either group (no network interfaces, checked 2026-10-19),
# so both are adopted here with no rules at all: the system has no
# inbound access, which substrate-parameters.yaml declares. ---
resource "aws_default_security_group" "default" {
  vpc_id = data.aws_vpc.default.id
}

resource "aws_default_security_group" "default_west" {
  provider = aws.west
  vpc_id   = data.aws_vpc.default_west.id
}

# --- Security Hub SSM.7 and EC2.182 (2026-10-26, found in the weekly
# audit log review, #70): account settings that stop SSM documents and
# EBS snapshots from being shared publicly. Both were off in both
# Regions. Neither blocks sharing with named accounts. ---
resource "aws_ssm_service_setting" "documents_no_public_sharing" {
  setting_id    = "arn:aws:ssm:us-east-2:${local.suffix}:servicesetting/ssm/documents/console/public-sharing-permission"
  setting_value = "Disable"
}

resource "aws_ssm_service_setting" "documents_no_public_sharing_west" {
  provider      = aws.west
  setting_id    = "arn:aws:ssm:us-west-2:${local.suffix}:servicesetting/ssm/documents/console/public-sharing-permission"
  setting_value = "Disable"
}

resource "aws_ebs_snapshot_block_public_access" "main" {
  state = "block-all-sharing"
}

resource "aws_ebs_snapshot_block_public_access" "west" {
  provider = aws.west
  state    = "block-all-sharing"
}
