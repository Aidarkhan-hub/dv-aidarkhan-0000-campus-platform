# ---------------------------------------------------------------------------
# CI -> AWS without long-lived keys: GitHub Actions OIDC.
# The role can push to ECR and run the deploy script on the server via SSM.
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_owner     = split("/", var.github_repo)[0]
  github_repo_name = split("/", var.github_repo)[1]
  github_sub_repos = [
    var.github_repo,
    "${local.github_owner}@*/${local.github_repo_name}@*",
  ]
  github_oidc_arn = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
}

data "aws_iam_policy_document" "github_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    # Only main, release tags and the two deployment environments - never PRs from forks.
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      # GitHub now puts immutable IDs into "sub" (repo:owner@<id>/name@<id>:...);
      # both the classic and the ID form are accepted.
      values = flatten([
        for r in local.github_sub_repos : [
          "repo:${r}:ref:refs/heads/main",
          "repo:${r}:ref:refs/tags/v*",
          "repo:${r}:environment:staging",
          "repo:${r}:environment:production",
        ]
      ])
    }
  }
}

resource "aws_iam_role" "github_actions" {
  name                 = "${local.p}-github-actions"
  assume_role_policy   = data.aws_iam_policy_document.github_assume.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "github_actions" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPushPullOwnRepo"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload",
      "ecr:DescribeImages", "ecr:GetDownloadUrlForLayer", "ecr:InitiateLayerUpload",
      "ecr:PutImage", "ecr:UploadLayerPart", "ecr:DescribeImageScanFindings",
    ]
    resources = [aws_ecr_repository.app.arn]
  }

  statement {
    sid       = "RunDeployOnServer"
    actions   = ["ssm:SendCommand"]
    resources = [aws_instance.server.arn, "arn:aws:ssm:${var.aws_region}::document/AWS-RunShellScript"]
  }

  statement {
    sid       = "ReadCommandResults"
    actions   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations", "ec2:DescribeInstances"]
    resources = ["*"]
  }

  statement {
    sid     = "RecordDeployedTag"
    actions = ["ssm:PutParameter", "ssm:GetParameter"]
    resources = [
      "arn:aws:ssm:${var.aws_region}:${local.account_id}:parameter${local.ssm_path}/deploy/*",
    ]
  }
}

resource "aws_iam_role_policy" "github_actions" {
  name   = "${local.p}-github-actions-policy"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.github_actions.json
}
