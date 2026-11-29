# Part 6: Okta users get into the cluster through their Identity Center role.
# The read only group can view workloads in the portal namespace, and nothing else (no Secrets).
resource "aws_eks_access_entry" "readonly" {
  count         = var.readonly_role_arn == "" ? 0 : 1
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = var.readonly_role_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "readonly" {
  count         = var.readonly_role_arn == "" ? 0 : 1
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = var.readonly_role_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["portal"]
  }

  depends_on = [aws_eks_access_entry.readonly]
}
