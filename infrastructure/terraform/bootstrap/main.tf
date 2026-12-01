/*
==============================================================================
Bootstrap: Terraform Remote State Infrastructure
==============================================================================
Provisions bootstrap resources for Terraform remote state:
- S3 bucket for state storage with versioning and encryption

State starts local on the first apply, then is migrated into this bucket
(key bootstrap/terraform.tfstate). Must be applied before the main infrastructure.
The bucket is protected from deletion: force_destroy = false + prevent_destroy.

==============================================================================
*/

provider "aws" {
  region = "us-east-1"
}

# S3 Bucket for Terraform State
resource "aws_s3_bucket" "tfstate" {
  bucket        = "${var.project}-tfstate"
  force_destroy = false # never empty the state bucket automatically

  tags = {
    Name = "${var.project}-tfstate"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# S3 Bucket Versioning
resource "aws_s3_bucket_versioning" "tfstate_versioning" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

# S3 Bucket Server-Side Encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate_sse" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    # Block SSE-C: a caller supplying their own key could write state we can't read back.
    blocked_encryption_types = ["SSE-C"]
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# S3 Bucket Public Access Block
resource "aws_s3_bucket_public_access_block" "tfstate_block_access" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 Bucket Policy: deny any request not made over TLS
data "aws_iam_policy_document" "tfstate_tls_only" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.tfstate.arn, "${aws_s3_bucket.tfstate.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  policy = data.aws_iam_policy_document.tfstate_tls_only.json

  # Avoids a race where S3 rejects the policy while the public access block is still applying
  depends_on = [aws_s3_bucket_public_access_block.tfstate_block_access]
}
