variable "region" {
  type    = string
  default = "us-east-2"
}

variable "cluster_name" {
  type    = string
  default = "lakeview-eks"
}

variable "kubernetes_version" {
  description = "An EKS version in standard support. Check: aws eks describe-cluster-versions --query 'clusterVersions[].clusterVersion'"
  type        = string
  default     = "1.35"
}

variable "my_ip" {
  description = "Your public IP. The cluster API and the app are reachable only from here."
  type        = string
}

variable "domain_name" {
  description = "Route 53 hosted zone you own, e.g. lakeview-lab.com"
  type        = string
}

variable "app_subdomain" {
  type    = string
  default = "portal-k8s"
}

variable "readonly_role_arn" {
  description = "Lab 6: the Identity Center Lakeview-Dev-ReadOnly role ARN WITHOUT its path (see LAB-GUIDE). Empty skips it."
  type        = string
  default     = ""
}

variable "node_instance_types" {
  type    = list(string)
  default = ["t3.large"]
}
