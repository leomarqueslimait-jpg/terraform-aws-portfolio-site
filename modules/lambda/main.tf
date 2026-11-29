data "archive_file" "lambda_zip" {
  type        = "zip"
  output_path = "${path.module}/lambda.zip"
  source_dir  = "${path.module}/src"
}

resource "aws_lambda_function" "contact" {
  function_name = "${var.project_name}-lambda"
  role          = var.lambda_role_arn
  runtime       = "python3.12"
  handler       = "handler.lambda_handler"
  filename      = data.archive_file.lambda_zip.output_path
  #redeploys python file if file has been changed
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  timeout          = 10

  environment {
    variables = {
      DYNAMODB_TABLE = var.dynamodb_table_name
      NOTIFY_EMAIL   = var.notify_email
      SENDER_EMAIL   = var.sender_email
    }
  }
  tags = merge(var.tags, { Name = "${var.project_name}-contact-function" })
}

