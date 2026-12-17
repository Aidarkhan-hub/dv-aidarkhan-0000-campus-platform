# ---------------------------------------------------------------------------
# Node identity: one instance profile for both k3s nodes. No access keys on
# any VM or pod; boto3 / aws cli / External Secrets use IMDSv2 credentials.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = "${local.p}-node-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "node_ssm_core" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "node_ecr_read" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

data "aws_iam_policy_document" "node" {
  statement {
    sid       = "ReadOwnSecrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = ["arn:aws:ssm:${var.aws_region}:${local.account_id}:parameter${local.ssm_path}/*"]
  }

  statement {
    sid     = "WriteNodeTokenAndDeployState"
    actions = ["ssm:PutParameter"]
    resources = [
      "arn:aws:ssm:${var.aws_region}:${local.account_id}:parameter${local.ssm_path}/k3s/node-token",
    ]
  }

  statement {
    sid       = "DecryptSecureStrings"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.aws_region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "BucketsList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.backups.arn, aws_s3_bucket.files.arn]
  }

  statement {
    sid     = "BucketsObjects"
    actions = ["s3:GetObject", "s3:PutObject"]
    resources = [
      "${aws_s3_bucket.backups.arn}/*",
      "${aws_s3_bucket.files.arn}/*",
    ]
  }

  dynamic "statement" {
    for_each = var.logging_stack == "cloud-logging-fluentbit" ? [1] : []
    content {
      sid = "FluentBitToCloudWatch"
      actions = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogStreams",
      ]
      resources = ["${aws_cloudwatch_log_group.pods[0].arn}:*"]
    }
  }
}

resource "aws_iam_role_policy" "node" {
  name   = "${local.p}-node-policy"
  role   = aws_iam_role.node.id
  policy = data.aws_iam_policy_document.node.json
}

resource "aws_iam_instance_profile" "node" {
  name = "${local.p}-node-profile"
  role = aws_iam_role.node.name
}
