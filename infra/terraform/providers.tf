provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "${var.resource_prefix}-campus-platform"
      Owner     = var.resource_prefix
      ManagedBy = "terraform"
      Course    = "CSS4003"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  p          = var.resource_prefix
  account_id = data.aws_caller_identity.current.account_id
  az         = data.aws_availability_zones.available.names[0]
  ssm_path   = "/${var.resource_prefix}"
  # managed-k8s-if-credits falls back to k3s-2-nodes on this track (see docs/adr/0001)
  agent_count = var.cluster_variant == "k3s-1-node" ? (var.extra_agent_for_1_node ? 1 : 0) : 1
}
