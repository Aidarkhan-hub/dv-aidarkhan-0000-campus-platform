# Least privilege:
#  - internet -> server: only 80/443 (Traefik ingress). SSH only from admin_cidr, if set.
#  - server <-> agent: cluster traffic inside the VPC only.
#  - agent: no inbound from the internet at all; it has no public IP either.
#  - Kubernetes API (6443) is NOT exposed: kubectl runs on the server via SSM.

resource "aws_security_group" "server" {
  name        = "${local.p}-sg-server"
  description = "k3s server: public ingress 80/443, cluster traffic from agents"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.p}-sg-server" }
}

resource "aws_security_group" "agent" {
  name        = "${local.p}-sg-agent"
  description = "k3s agent in private subnet: only cluster traffic from the server"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.p}-sg-agent" }
}

resource "aws_vpc_security_group_ingress_rule" "server_http" {
  security_group_id = aws_security_group.server.id
  description       = "HTTP to Traefik ingress"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0107 public web ingress is the point of this rule
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "server_https" {
  security_group_id = aws_security_group.server.id
  description       = "HTTPS to Traefik ingress"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0107 public web ingress is the point of this rule
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "server_ssh_admin" {
  count             = var.admin_cidr == "" ? 0 : 1
  security_group_id = aws_security_group.server.id
  description       = "SSH only from the admin IP"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_ingress_rule" "server_from_agent" {
  security_group_id            = aws_security_group.server.id
  description                  = "k3s cluster traffic (API, flannel VXLAN, kubelet) and NAT from the agent"
  referenced_security_group_id = aws_security_group.agent.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "agent_from_server" {
  security_group_id            = aws_security_group.agent.id
  description                  = "k3s cluster traffic from the server only"
  referenced_security_group_id = aws_security_group.server.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "agent_from_agent" {
  security_group_id            = aws_security_group.agent.id
  description                  = "pod traffic between agents (if more are added)"
  referenced_security_group_id = aws_security_group.agent.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_egress_rule" "server_all" {
  security_group_id = aws_security_group.server.id
  description       = "egress: packages, ECR, SSM, NAT for the private subnet"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0104 nodes must reach ECR/SSM/S3 and package mirrors
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_egress_rule" "agent_all" {
  security_group_id = aws_security_group.agent.id
  description       = "egress via the NAT on the server"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0104 nodes must reach ECR/SSM/S3 via NAT
  ip_protocol       = "-1"
}
