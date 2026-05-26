variable "domain_name" {
  description = "Domain name to verify with SES"
  type        = string
}

variable "aws_region" {
  description = "AWS region - used for MAIL FROM MX record"
  type        = string
}

variable "project_name" {
  description = "Project name - used for naming IAM resources"
  type        = string
}

variable "tags" {
  description = "Resource tags"
  type        = map(string)
}