# EKS Pod Identity: each controller's service account gets its own IAM role.
# Pods never see access keys; the agent hands them short lived credentials.
data "aws_caller_identity" "current" {}

data "aws_route53_zone" "lab" {
  count = var.domain_name == "" ? 0 : 1
  name  = var.domain_name
}

locals {
  use_domain = var.domain_name != ""

  all_pod_roles = {
    "ebs-csi" = {
      namespace       = "kube-system"
      service_account = "ebs-csi-controller-sa"
      managed_policy  = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
      inline_policy   = null
    }
    "aws-load-balancer-controller" = {
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
      managed_policy  = null
      inline_policy   = file("${path.module}/policies/aws-load-balancer-controller-v2.17.1.json")
    }
    "external-secrets" = {
      namespace       = "external-secrets"
      service_account = "external-secrets"
      managed_policy  = null
      inline_policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
          Effect   = "Allow"
          Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
          Resource = aws_secretsmanager_secret.portal_db.arn # this one secret, nothing else
        }]
      })
    }
    "external-dns" = {
      namespace       = "external-dns"
      service_account = "external-dns"
      managed_policy  = null
      inline_policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            Effect   = "Allow"
            Action   = ["route53:ChangeResourceRecordSets"]
            Resource = local.use_domain ? data.aws_route53_zone.lab[0].arn : "arn:aws:route53:::hostedzone/none" # only the lab zone
          },
          {
            Effect   = "Allow"
            Action   = ["route53:ListHostedZones", "route53:ListResourceRecordSets", "route53:ListTagsForResources"]
            Resource = "*"
          },
        ]
      })
    }
  }

  # ExternalDNS only exists when there's a domain to manage.
  pod_roles = { for k, v in local.all_pod_roles : k => v if local.use_domain || k != "external-dns" }
}

resource "aws_iam_role" "pod" {
  for_each = local.pod_roles
  name     = "${var.cluster_name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = { StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id } }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "pod" {
  for_each   = { for k, v in local.pod_roles : k => v if v.managed_policy != null }
  role       = aws_iam_role.pod[each.key].name
  policy_arn = each.value.managed_policy
}

resource "aws_iam_role_policy" "pod" {
  for_each = { for k, v in local.pod_roles : k => v if v.inline_policy != null }
  name     = each.key
  role     = aws_iam_role.pod[each.key].id
  policy   = each.value.inline_policy
}

# The EBS CSI association is made by its add on above; the rest are made here.
resource "aws_eks_pod_identity_association" "controllers" {
  for_each        = { for k, v in local.pod_roles : k => v if k != "ebs-csi" }
  cluster_name    = aws_eks_cluster.this.name
  namespace       = each.value.namespace
  service_account = each.value.service_account
  role_arn        = aws_iam_role.pod[each.key].arn
}
