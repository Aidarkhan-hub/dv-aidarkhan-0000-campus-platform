terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Remote state in S3 (never in git). Created once by scripts/create-state-bucket.sh.
  # terraform init -backend-config="bucket=<prefix>-tfstate" -backend-config="region=<region>"
  backend "s3" {
    key          = "campus-platform/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
