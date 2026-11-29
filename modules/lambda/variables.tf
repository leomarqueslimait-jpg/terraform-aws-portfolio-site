variable "lambda_role_arn" {
  description = "IAM role ARN - the role Lambda will assume when it runs"
  type        = string
}

variable "dynamodb_table_name" {
  description = "DynamoDB table name - passed to Lambda as DYNAMODB_TABLE enviroment variable. Used by the handler to connect to the correct table at runtime"
  type        = string
}

variable "tags" {
  description = "Tags from locals in infra/main.tf"
  type        = map(string)
}

variable "project_name" {
  description = "Project name - used to name the REST API and stage"
  type        = string
}

variable "notify_email" {
  description = "Recipient of contact form notification emails"
  type        = string
}

variable "sender_email" {
  description = "From address for notification emails - must be on an SES-verified domain"
  type        = string
}
