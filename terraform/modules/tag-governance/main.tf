data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}

# Workload operator role: the principal that governance controls are attached to.

data "aws_iam_policy_document" "operator_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
  }
}

resource "aws_iam_role" "operator" {
  name               = "${var.name_prefix}-workload-operator"
  assume_role_policy = data.aws_iam_policy_document.operator_trust.json
}

resource "aws_iam_role_policy_attachment" "operator_ec2" {
  role       = aws_iam_role.operator.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2FullAccess"
}

data "aws_iam_policy_document" "require_tag" {
  statement {
    sid       = "DenyRunInstancesWithout${var.required_tag_key}"
    effect    = "Deny"
    actions   = ["ec2:RunInstances"]
    resources = ["arn:aws:ec2:*:*:instance/*"]

    condition {
      test     = "Null"
      variable = "aws:RequestTag/${var.required_tag_key}"
      values   = ["true"]
    }
  }
}

resource "aws_iam_policy" "require_tag" {
  name        = "${var.name_prefix}-require-${lower(var.required_tag_key)}-tag"
  description = "Denies launching EC2 instances without a ${var.required_tag_key} tag."
  policy      = data.aws_iam_policy_document.require_tag.json
}

resource "aws_iam_role_policy_attachment" "operator_require_tag" {
  role       = aws_iam_role.operator.name
  policy_arn = aws_iam_policy.require_tag.arn
}

# AWS Config: detective control for resources that bypass the IAM deny.

resource "aws_s3_bucket" "config" {
  count = var.create_config_recorder ? 1 : 0

  #checkov:skip=CKV_AWS_18:Access logging would need a second bucket for short-lived compliance snapshots.
  #checkov:skip=CKV_AWS_144:Replication doubles storage cost for disposable compliance history.
  #checkov:skip=CKV_AWS_145:SSE-S3 (default) is sufficient; SSE-KMS adds request costs.
  #checkov:skip=CKV_AWS_21:History expires after 90 days; versioning adds cost without benefit.
  #checkov:skip=CKV2_AWS_62:No consumer for bucket event notifications.
  bucket        = "${var.name_prefix}-config-${local.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "config" {
  count = var.create_config_recorder ? 1 : 0

  bucket                  = aws_s3_bucket.config[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "config" {
  count = var.create_config_recorder ? 1 : 0

  bucket = aws_s3_bucket.config[0].id

  rule {
    id     = "expire-config-history"
    status = "Enabled"

    filter {}

    expiration {
      days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "config_bucket" {
  count = var.create_config_recorder ? 1 : 0

  statement {
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.config[0].arn]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.config[0].arn}/AWSLogs/${local.account_id}/Config/*"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_s3_bucket_policy" "config" {
  count = var.create_config_recorder ? 1 : 0

  bucket = aws_s3_bucket.config[0].id
  policy = data.aws_iam_policy_document.config_bucket[0].json
}

data "aws_iam_policy_document" "config_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "config" {
  count = var.create_config_recorder ? 1 : 0

  name               = "${var.name_prefix}-config-recorder"
  assume_role_policy = data.aws_iam_policy_document.config_trust.json
}

resource "aws_iam_role_policy_attachment" "config" {
  count = var.create_config_recorder ? 1 : 0

  role       = aws_iam_role.config[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWS_ConfigRole"
}

# Recording only the evaluated types keeps Config's per-item charges low.
resource "aws_config_configuration_recorder" "this" {
  #checkov:skip=CKV2_AWS_48:Deliberate cost trade-off; only the types the tagging rule evaluates are recorded.
  count = var.create_config_recorder ? 1 : 0

  name     = "${var.name_prefix}-recorder"
  role_arn = aws_iam_role.config[0].arn

  recording_group {
    all_supported  = false
    resource_types = ["AWS::EC2::Instance", "AWS::EC2::Volume"]

    recording_strategy {
      use_only = "INCLUSION_BY_RESOURCE_TYPES"
    }
  }
}

resource "aws_config_delivery_channel" "this" {
  count = var.create_config_recorder ? 1 : 0

  name           = "${var.name_prefix}-delivery"
  s3_bucket_name = aws_s3_bucket.config[0].bucket

  depends_on = [aws_config_configuration_recorder.this, aws_s3_bucket_policy.config]
}

resource "aws_config_configuration_recorder_status" "this" {
  #checkov:skip=CKV2_AWS_45:See CKV2_AWS_48 on the recorder.
  count = var.create_config_recorder ? 1 : 0

  name       = aws_config_configuration_recorder.this[0].name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}

resource "aws_config_config_rule" "required_tags" {
  name        = "${var.name_prefix}-required-tags"
  description = "Flags EC2 instances and volumes missing the ${var.required_tag_key} tag."

  source {
    owner             = "AWS"
    source_identifier = "REQUIRED_TAGS"
  }

  input_parameters = jsonencode({ tag1Key = var.required_tag_key })

  scope {
    compliance_resource_types = ["AWS::EC2::Instance", "AWS::EC2::Volume"]
  }

  depends_on = [aws_config_configuration_recorder_status.this]
}

resource "aws_ce_cost_allocation_tag" "this" {
  count = var.activate_cost_allocation_tag ? 1 : 0

  tag_key = var.required_tag_key
  status  = "Active"
}
