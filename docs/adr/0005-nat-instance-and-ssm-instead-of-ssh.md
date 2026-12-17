# 0005. Network: NAT on the k3s server, SSM Session Manager instead of SSH

- Status: accepted
- Date: 2026-12

## Context

The private agent needs outbound internet access (packages, k3s, ECR) but no inbound.
A managed NAT Gateway costs about $32/month plus data processing, which is more
than both VMs together.

## Decision

- The k3s server routes the private subnet's egress (`source_dest_check = false`,
  iptables MASQUERADE in the `platform-nat` systemd unit). The private route table points
  `0.0.0.0/0` at the server's ENI. S3 traffic uses a free **gateway VPC endpoint**.
- Security groups:

  | Rule | Source | Port | Why |
  |---|---|---|---|
  | server ingress | 0.0.0.0/0 | 80, 443 | Traefik ingress, the only public entry |
  | server ingress | admin_cidr (optional, default **off**) | 22 | SSH only from my IP, if enabled |
  | server ingress | agent SG | all | k3s API, flannel VXLAN, kubelet, NAT |
  | agent ingress | server SG / agent SG | all | cluster traffic only |
  | default SG | — | — | no rules at all |

- **No SSH by default.** `aws ssm start-session` uses the instance role and IAM, and
  leaves an audit trail in CloudTrail. The Kubernetes API (6443) is never opened to
  the internet. CI deploys through SSM Run Command (ADR 0006).

## Consequences

- If the server is down, the agent loses egress. Running pods keep working, but
  new image pulls fail. This is acceptable here.
- `nc -vz <public_ip> 5432` from a laptop times out (the proof that the DB is not public).
  The agent has no public IP at all.
