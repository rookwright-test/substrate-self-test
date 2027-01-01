# The backup vault (cost minimum, issue rookwright/substrate#96,
# 2027-01-01). The database, its daily backups and the weekly restore
# tests (cp-4, cp-9.1, cp-10) were removed to cut the self-test's AWS
# cost. The vault stays until its last recovery points expire (14 days
# after the final backup, by about 2027-01-15): AWS refuses to delete a
# vault that still holds any, and left out of Terraform it would show up
# as an unmanaged resource. Remove it after that.

resource "aws_backup_vault" "main" {
  name        = "substrate-self-test"
  kms_key_arn = aws_kms_key.app.arn
}

# The restore checks' logs, kept their full 365 days after the checks
# themselves were removed (2027-01-01): they are the record of every
# restore test's validation. Storage only, a few cents a month. Remove
# them after 2028-01-01, when the last entry has aged out.
resource "aws_cloudwatch_log_group" "restore_prober" {
  name              = "/aws/lambda/substrate-restore-prober"
  retention_in_days = 365
}

resource "aws_cloudwatch_log_group" "restore_validator" {
  name              = "/aws/lambda/substrate-restore-validator"
  retention_in_days = 365
}
