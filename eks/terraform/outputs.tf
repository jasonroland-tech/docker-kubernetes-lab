output "update_kubeconfig" {
  value = "aws eks update-kubeconfig --name ${aws_eks_cluster.this.name} --region ${var.region}"
}

output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "vpc_id" {
  value = aws_vpc.eks.id
}

output "ecr_repository" {
  value = aws_ecr_repository.portal.repository_url
}

output "certificate_arn" {
  value = aws_acm_certificate_validation.portal.certificate_arn
}

output "app_hostname" {
  value = local.app_hostname
}

output "hosted_zone_id" {
  value = data.aws_route53_zone.lab.zone_id
}
