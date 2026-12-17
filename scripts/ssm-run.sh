#!/usr/bin/env bash
# Runs a command on the k3s server through SSM Run Command and streams the result.
# Used by CI/CD (OIDC role) - the Kubernetes API is never exposed to the internet.
#
# Usage: scripts/ssm-run.sh "COMMAND"        e.g. "/opt/platform/ops/deploy.sh v1.2.0"
# Needs: aws cli with credentials, RESOURCE_PREFIX and AWS_REGION (from variant.env).
# Exit codes: the remote command's exit code (1 if it could not be run).
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -n "${1:-}" && "${1:-}" != -h ]] || { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
set -a
# shellcheck disable=SC1091
. ./variant.env
set +a
export AWS_DEFAULT_REGION="$AWS_REGION"

iid="$(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=$RESOURCE_PREFIX-k3s-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)"
[[ "$iid" == i-* ]] || { echo "server instance not found/running" >&2; exit 1; }

params="$(python3 -c 'import json,sys; print(json.dumps({"commands": [sys.argv[1]], "executionTimeout": ["900"]}))' "$1")"
cid="$(aws ssm send-command --instance-ids "$iid" --document-name AWS-RunShellScript \
  --comment "github-actions ${GITHUB_RUN_ID:-manual}" --parameters "$params" \
  --query Command.CommandId --output text)"
echo "SSM command $cid on $iid: $1"

status=Pending
for _ in $(seq 1 180); do
  sleep 5
  status="$(aws ssm get-command-invocation --command-id "$cid" --instance-id "$iid" \
    --query Status --output text 2>/dev/null || echo Pending)"
  case "$status" in Pending|InProgress|Delayed) continue ;; *) break ;; esac
done
aws ssm get-command-invocation --command-id "$cid" --instance-id "$iid" \
  --query '[StandardOutputContent, StandardErrorContent]' --output text || true
echo "status: $status"
[[ "$status" == Success ]]
