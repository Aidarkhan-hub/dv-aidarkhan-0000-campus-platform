#!/usr/bin/env bash
# Node bootstrap, called by cloud-init user data (infra/terraform/templates/*.tftpl).
# Reads /etc/platform.env written by user data. Idempotent: safe to re-run.
#
# Usage: bootstrap-node.sh server|agent
# Exit codes: 0 ok, 1 failure, 2 usage error.
set -euo pipefail

usage() { sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
role="${1:-}"
[[ "$role" == server || "$role" == agent ]] || usage 2
[[ $EUID -eq 0 ]] || { echo "must run as root" >&2; exit 1; }

set -a
# shellcheck disable=SC1091
. /etc/platform.env
set +a
log() { printf '%s bootstrap-%s: %s\n' "$(date -u +%FT%TZ)" "$role" "$*"; }

install_awscli() {
  command -v aws >/dev/null && return
  log "installing AWS CLI v2"
  local tmp; tmp="$(mktemp -d)"
  curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "$tmp/awscli.zip"
  unzip -q "$tmp/awscli.zip" -d "$tmp"
  "$tmp/aws/install" --update
  rm -rf "$tmp"
}

setup_nat() {
  # The server routes the private subnet's egress (cheap NAT instance, ADR 0005).
  log "enabling NAT for $PRIVATE_SUBNET_CIDR"
  cat > /etc/sysctl.d/90-platform-nat.conf <<CONF
net.ipv4.ip_forward = 1
CONF
  sysctl -q --system
  cat > /usr/local/sbin/platform-nat.sh <<'NAT'
#!/usr/bin/env bash
set -euo pipefail
. /etc/platform.env
dev="$(ip route show default | awk '{print $5; exit}')"
iptables -t nat -C POSTROUTING -s "$PRIVATE_SUBNET_CIDR" -o "$dev" -j MASQUERADE 2>/dev/null \
  || iptables -t nat -A POSTROUTING -s "$PRIVATE_SUBNET_CIDR" -o "$dev" -j MASQUERADE
iptables -C FORWARD -s "$PRIVATE_SUBNET_CIDR" -j ACCEPT 2>/dev/null || iptables -I FORWARD -s "$PRIVATE_SUBNET_CIDR" -j ACCEPT
iptables -C FORWARD -d "$PRIVATE_SUBNET_CIDR" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD -d "$PRIVATE_SUBNET_CIDR" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
NAT
  chmod 0755 /usr/local/sbin/platform-nat.sh
  cat > /etc/systemd/system/platform-nat.service <<'UNIT'
[Unit]
Description=NAT for the private subnet (campus platform)
After=network-online.target k3s.service
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/platform-nat.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now platform-nat.service
}

server() {
  # Pod/Service CIDRs must not overlap the VPC (10.X.0.0/16). k3s defaults are
  # 10.42.0.0/16 and 10.43.0.0/16, which collide with e.g. vpc_cidr 10.42.0.0/16.
  setup_nat
  install_awscli
  log "installing k3s $K3S_VERSION (server)"
  curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="$K3S_VERSION" sh -s - server \
    --node-name "$NODE_NAME" \
    --node-label "$NODE_LABELS" \
    --write-kubeconfig-mode 0600 \
    --secrets-encryption \
    --cluster-cidr 172.20.0.0/16 \
    --service-cidr 172.21.0.0/16 \
    --kube-apiserver-arg=audit-log-path=/var/log/k3s-audit.log \
    --kube-apiserver-arg=audit-log-maxage=7
  until [[ -s /var/lib/rancher/k3s/server/node-token ]]; do sleep 2; done
  systemctl restart platform-nat.service   # k3s rewrote iptables; re-assert NAT rules

  log "publishing the join token to SSM ($SSM_PATH/k3s/node-token)"
  aws ssm put-parameter --name "$SSM_PATH/k3s/node-token" --type SecureString --overwrite \
    --value "$(cat /var/lib/rancher/k3s/server/node-token)" >/dev/null

  install -m 0644 /dev/null /etc/profile.d/platform.sh
  echo 'export KUBECONFIG=/etc/rancher/k3s/k3s.yaml' > /etc/profile.d/platform.sh

  # refresh the ECR pull secret every 6 h (ECR tokens live 12 h)
  cat > /etc/systemd/system/platform-ecr-refresh.service <<'UNIT'
[Unit]
Description=Refresh ECR image pull secret
After=k3s.service
[Service]
Type=oneshot
ExecStart=/opt/platform/ops/ecr-refresh.sh
UNIT
  cat > /etc/systemd/system/platform-ecr-refresh.timer <<'UNIT'
[Unit]
Description=Refresh ECR pull secret every 6 hours
[Timer]
OnBootSec=2min
OnUnitActiveSec=6h
[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload
  systemctl enable --now platform-ecr-refresh.timer

  /opt/platform/ops/bootstrap-cluster.sh
}

agent() {
  install_awscli
  log "waiting for the join token in SSM"
  local token=""
  for _ in $(seq 1 90); do
    token="$(aws ssm get-parameter --with-decryption --name "$SSM_PATH/k3s/node-token" \
      --query Parameter.Value --output text 2>/dev/null || true)"
    [[ -n "$token" && "$token" != PLACEHOLDER* ]] && break
    sleep 10
  done
  [[ -n "$token" && "$token" != PLACEHOLDER* ]] || { log "no join token after 15 min"; exit 1; }
  until curl -sk --max-time 3 "https://$SERVER_IP:6443/ping" >/dev/null; do sleep 5; done
  log "installing k3s $K3S_VERSION (agent) -> $SERVER_IP"
  curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="$K3S_VERSION" \
    K3S_URL="https://$SERVER_IP:6443" K3S_TOKEN="$token" sh -s - agent \
    --node-name "$NODE_NAME" --node-label "$NODE_LABELS"
}

"$role"
log "done"
