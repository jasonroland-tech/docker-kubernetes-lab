# ---------- Image registry ----------
resource "aws_ecr_repository" "portal" {
  name                 = "lakeview/portal-k8s"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration {
    scan_on_push = true
  }
}

# ---------- Database password: the container lives here, the value is set by a command ----------
resource "aws_secretsmanager_secret" "portal_db" {
  name                    = "lakeview/portal/db"
  description             = "Postgres password for the portal on EKS. Value set outside Terraform so it never lands in state."
  recovery_window_in_days = 0 # lab: allow immediate re-create
}

# ---------- Optional: HTTPS certificate for the app hostname (only when domain_name is set) ----------
locals {
  app_hostname = local.use_domain ? "${var.app_subdomain}.${var.domain_name}" : ""
}

resource "aws_acm_certificate" "portal" {
  count             = local.use_domain ? 1 : 0
  domain_name       = local.app_hostname
  validation_method = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = local.use_domain ? { for o in aws_acm_certificate.portal[0].domain_validation_options : o.domain_name => o } : {}
  zone_id  = data.aws_route53_zone.lab[0].zone_id
  name     = each.value.resource_record_name
  type     = each.value.resource_record_type
  records  = [each.value.resource_record_value]
  ttl      = 60
}

resource "aws_acm_certificate_validation" "portal" {
  count                   = local.use_domain ? 1 : 0
  certificate_arn         = aws_acm_certificate.portal[0].arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}
