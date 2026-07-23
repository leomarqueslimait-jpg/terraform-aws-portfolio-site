# Standalone hosting for the student enrollment form (version_2 in the
# s3-lambda-processor repo) at students.<domain_name>. Deliberately not
# reusing modules/cloudfront (which hardcodes a "www." alias alongside the
# apex) or modules/route53 (whose cert covers only the apex + www) - this
# gets its own bucket, cert, and distribution so nothing here touches the
# infra the live main site depends on.

module "students_bucket" {
  source              = "../modules/s3"
  website_bucket_name = "leonardomarqueslima-students"
  tags                 = local.tags
}

resource "aws_acm_certificate" "students" {
  provider          = aws.us_east_1
  domain_name       = "students.${var.domain_name}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.tags, { Name = "students-subdomain-cert" })
}

data "aws_route53_zone" "domain" {
  name         = var.domain_name
  private_zone = false
}

resource "aws_route53_record" "students_cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.students.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }
  zone_id = data.aws_route53_zone.domain.zone_id
  name    = each.value.name
  type    = each.value.type
  records = [each.value.record]
  ttl     = 60
}

resource "aws_acm_certificate_validation" "students" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.students.arn
  validation_record_fqdns = [for record in aws_route53_record.students_cert_validation : record.fqdn]
}

resource "aws_cloudfront_origin_access_control" "students" {
  name                              = "students-${var.domain_name}-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "students" {
  aliases             = ["students.${var.domain_name}"]
  enabled             = true
  default_root_object = "index.html"
  comment             = "students.${var.domain_name} CDN"

  origin {
    domain_name              = module.students_bucket.bucket_regional_domain
    origin_id                = "s3-students-${var.domain_name}"
    origin_access_control_id = aws_cloudfront_origin_access_control.students.id
  }

  default_cache_behavior {
    target_origin_id       = "s3-students-${var.domain_name}"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    default_ttl            = 86400
    max_ttl                = 31536000

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.students.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  price_class = "PriceClass_200"

  tags = merge(local.tags, { Name = "students-${var.domain_name}-cdn" })
}

data "aws_iam_policy_document" "allow_cloudfront_students" {
  statement {
    effect  = "Allow"
    actions = ["s3:GetObject"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    resources = ["${module.students_bucket.bucket_arn}/*"]

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.students.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "allow_cloudfront_students" {
  bucket = module.students_bucket.bucket_id
  policy = data.aws_iam_policy_document.allow_cloudfront_students.json
}

resource "aws_route53_record" "students" {
  zone_id = data.aws_route53_zone.domain.zone_id
  name    = "students.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.students.domain_name
    zone_id                = aws_cloudfront_distribution.students.hosted_zone_id
    evaluate_target_health = false
  }
}