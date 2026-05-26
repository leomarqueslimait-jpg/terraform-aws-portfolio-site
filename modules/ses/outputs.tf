output "smtp_username" {
  description = "SES SMTP username (IAM access key ID)"
  value       = aws_iam_access_key.ses_smtp.id
}

output "smtp_secret" {
  description = "IAM secret key - use to derive SMTP password (see Gmail setup steps)"
  value       = aws_iam_access_key.ses_smtp.secret
  sensitive   = true
}