variable "dynamodb_arn" {
  description = "DynamoDB table ARN - used to scope Lambda's write permission"
  type        = string
}

variable "tags" {
  description = "Tags from Locals in infra/main.tf"
  type        = map(string)
}

variable "project_name" {
  description = "Project name - used to name the REST API and stage"
  type        = string
}

variable "aws_region" {
  description = "Region where SES sends notification emails"
  type        = string
}
