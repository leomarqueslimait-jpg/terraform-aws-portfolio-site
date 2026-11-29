locals {
  tags = {
    Project     = var.project_name
    environment = "prod"
    Owner       = var.owner
    ManagedBy   = "Terraform"
  }
}


module "s3" {
  source              = "../modules/s3"
  website_bucket_name = var.website_bucket_name #must be same as project name
  tags                = local.tags
}

module "cloudfront" {
  source                 = "../modules/cloudfront"
  bucket_regional_domain = module.s3.bucket_regional_domain
  bucket_arn             = module.s3.bucket_arn
  bucket_id              = module.s3.bucket_id
  acm_certificate_arn    = module.route53.acm_certificate_arn
  domain_name            = var.domain_name
  tags                   = local.tags

}

module "dynamodb" {
  source             = "../modules/dynamodb"
  contact_table_name = var.contact_table_name
  tags               = local.tags
}

module "iam" {
  source       = "../modules/iam"
  dynamodb_arn = module.dynamodb.table_arn
  aws_region   = var.aws_region
  project_name = var.project_name
  tags         = local.tags
}

module "lambda" {
  source              = "../modules/lambda"
  lambda_role_arn     = module.iam.lambda_role_arn
  dynamodb_table_name = module.dynamodb.table_name
  notify_email        = var.notify_email
  sender_email        = "${var.sender_email_local_part}@${var.domain_name}"
  project_name        = var.project_name
  tags                = local.tags
}

module "api_gateway" {
  source               = "../modules/api_gateway"
  lambda_function_name = module.lambda.function_name
  lambda_invoke_arn    = module.lambda.invoke_arn
  project_name         = var.project_name
  tags                 = local.tags
}

module "ses" {
  source       = "../modules/ses"
  domain_name  = var.domain_name
  aws_region   = var.aws_region
  project_name = var.project_name
  tags         = local.tags
}

module "route53" {
  source                                 = "../modules/route53"
  domain_name                            = var.domain_name
  cloudfront_distribution_domain         = module.cloudfront.distribution_domain
  cloudfront_distribution_hosted_zone_id = module.cloudfront.cloudfront_distribution_hosted_zone_id
  tags                                   = local.tags

  providers = {
    aws.us_east_1 = aws.us_east_1
  }
}