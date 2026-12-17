#!/usr/bin/env bash
# Creates the S3 bucket for Terraform remote state (once, before `terraform init`).
# Usage: scripts/create-state-bucket.sh
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,3p' "$0"; exit 0; }
set -a
# shellcheck disable=SC1091
. ./variant.env
set +a
bucket="$RESOURCE_PREFIX-tfstate"
if aws s3api head-bucket --bucket "$bucket" 2>/dev/null; then
  echo "bucket $bucket already exists"
else
  if [[ "$AWS_REGION" == us-east-1 ]]; then
    aws s3api create-bucket --bucket "$bucket" --region "$AWS_REGION"
  else
    aws s3api create-bucket --bucket "$bucket" --region "$AWS_REGION" \
      --create-bucket-configuration LocationConstraint="$AWS_REGION"
  fi
fi
aws s3api put-public-access-block --bucket "$bucket" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-versioning --bucket "$bucket" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$bucket" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
echo
echo "Now run:"
echo "  cd infra/terraform && terraform init -backend-config=\"bucket=$bucket\" -backend-config=\"region=$AWS_REGION\""
