output "cloudfront_url" {
  description = "Website's public URL"
  value       = module.cloudfront.distribution_domain
}

output "api_endpoint" {
  description = "Contact form API URL - paste into index.html as API_ENDPOINT"
  value       = module.api_gateway.endpoint_url
}

output "s3_bucket_name" {
  description = "Name of S3 Bucket - used for sycing site files"
  value       = module.s3.bucket_id
}

output "cloudfront_distribution_id" {
  description = "Cloudfront distribution ID - used for cache invalidtaion"
  value       = module.cloudfront.distribution_id
}

output "smtp_username" {
  description = "SES SMTP username (IAM access key ID)"
  value       = module.ses.smtp_username
}

output "smtp_secret" {
  description = "IAM secret key - use to derive SMTP password (see Gmail setup steps)"
  value       = module.ses.smtp_secret
  sensitive   = true
}

output "students_bucket_name" {
  description = "Name of the students subdomain S3 bucket - used for syncing site files"
  value       = module.students_bucket.bucket_id
}

output "students_cloudfront_distribution_id" {
  description = "Students subdomain CloudFront distribution ID - used for cache invalidation"
  value       = aws_cloudfront_distribution.students.id
}