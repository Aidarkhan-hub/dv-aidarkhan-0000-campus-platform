data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  common_tpl_vars = {
    prefix      = local.p
    region      = var.aws_region
    ssm_path    = local.ssm_path
    k3s_version = var.k3s_version
  }
  # 1-node variant without the extra agent: the server also hosts the DB.
  server_labels = local.agent_count == 0 ? "platform/role=data" : "platform/role=edge"
}

# k3s server: control plane, Traefik ingress, monitoring/logging, NAT for the private subnet.
resource "aws_instance" "server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.server_instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.server.id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  key_name               = var.admin_cidr != "" && var.ssh_key_name != "" ? var.ssh_key_name : null
  source_dest_check      = false # it routes the private subnet's egress (NAT)

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 2          # pods (External Secrets, backups) can reach the role
  }

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/server.sh.tftpl", merge(local.common_tpl_vars, {
    github_repo         = var.github_repo
    private_subnet_cidr = var.private_subnet_cidr
    node_labels         = local.server_labels
  }))
  user_data_replace_on_change = true

  tags = { Name = "${local.p}-k3s-server", Role = "k3s-server" }

  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_eip" "server" {
  instance = aws_instance.server.id
  domain   = "vpc"
  tags     = { Name = "${local.p}-eip-ingress" }
}

# k3s agent in the PRIVATE subnet: database StatefulSet + app replicas.
resource "aws_instance" "agent" {
  count                  = local.agent_count
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.agent_instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.agent.id]
  iam_instance_profile   = aws_iam_instance_profile.node.name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/agent.sh.tftpl", merge(local.common_tpl_vars, {
    server_ip   = aws_instance.server.private_ip
    node_labels = "platform/role=data"
    node_name   = "${local.p}-agent-${count.index + 1}"
    github_repo = var.github_repo
  }))
  user_data_replace_on_change = true

  tags = { Name = "${local.p}-k3s-agent-${count.index + 1}", Role = "k3s-agent" }

  lifecycle {
    ignore_changes = [ami]
  }

  # the agent needs NAT (server) for packages before it can join
  depends_on = [aws_route_table_association.private]
}
