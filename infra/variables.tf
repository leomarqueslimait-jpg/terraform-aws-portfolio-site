

variable "contact_table_name" {
  description = "Name of the DynamoDB contacts table"
  type        = string
}

variable "aws_region" {
  description = "AWS region that will host infrastructure"
  type        = string
  default     = "us-east-1"
}

variable "website_bucket_name" {
  description = "Name of the website"
  type        = string
}

variable "project_name" {
  description = "Name of the project - it has to be the same as in bootstrap"
  type        = string
}

variable "domain_name" {
  description = "Custom domain name - added as CloudFront alias"
  type        = string
}

variable "owner" {
  description = "Owner of the project - used in resource tags"
  type        = string
}

variable "notify_email" {
  description = "Address that receives an email for every contact form submission"
  type        = string
  default     = "leomarqueslima@proton.me"
}

variable "sender_email_local_part" {
  description = "Local part of the From address on notification emails (sent from the SES-verified domain)"
  type        = string
  default     = "noreply"
}
