# What the shop keeps in AWS, and a server for it when one is asked for. docs/operations.md, "AWS", says how to use it.

terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # The bucket is given to `terraform init`. It has to exist already.
  backend "s3" {
    key          = "store-api.tfstate"
    use_lockfile = true
  }
}

# The region and the credentials come from the environment.
provider "aws" {
  default_tags {
    tags = { Project = var.name }
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

variable "name" {
  description = "What the names of everything begin with. Changing it later replaces the table and the bucket."
  type        = string
  default     = "store-api"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,39}$", var.name))
    error_message = "Only small letters, digits and hyphens, at most 40: it becomes part of the name of a bucket."
  }
}

variable "server" {
  description = "Without it, no server is made: the shop runs somewhere else."
  type = object({
    host          = string       # the name that customers type
    ssh_key       = string       # the public key of whoever runs Ansible
    ssh_from      = list(string) # the addresses that may use SSH, such as 198.51.100.7/32
    instance_type = optional(string, "t3.medium")
    disk_size     = optional(number, 40)
  })
  default = null

  validation {
    condition = var.server == null ? true : alltrue([
      for range in var.server.ssh_from : can(cidrhost(range, 0)) && !endswith(range, "/0")
    ])
    error_message = "ssh_from needs ranges such as 198.51.100.7/32, and not the whole internet."
  }
}

# The same table as Auth::Jwt::RevokedTokens.create_table makes.
resource "aws_dynamodb_table" "revoked_tokens" {
  name         = "${var.name}-revoked-tokens"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "jti"

  attribute {
    name = "jti"
    type = "S"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }
}

# Pictures of products and people. The names of buckets are shared by all accounts, so it has the number of this one.
resource "aws_s3_bucket" "uploads" {
  bucket = "${var.name}-uploads-${data.aws_caller_identity.current.account_id}"
}

# The store hands out links that work for five minutes.
resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket                  = aws_s3_bucket.uploads.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# What was deleted or overwritten by mistake can be brought back for 30 days, and the store itself cannot prevent it.
resource "aws_s3_bucket_versioning" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  bucket     = aws_s3_bucket.uploads.id
  depends_on = [aws_s3_bucket_versioning.uploads]

  rule {
    id     = "forget-deleted-files"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    expiration {
      expired_object_delete_marker = true
    }
  }
}

# All that the store may do in AWS. bin/aws-check compares it with what the store does.
data "aws_iam_policy_document" "store" {
  statement {
    actions = [
      "dynamodb:DescribeTable",
      "dynamodb:DescribeTimeToLive",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
    ]
    resources = [aws_dynamodb_table.revoked_tokens.arn]
  }

  statement {
    actions   = ["s3:DeleteObject", "s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/*"]
  }

  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.uploads.arn]
  }
}

resource "aws_iam_policy" "store" {
  name   = var.name
  policy = data.aws_iam_policy_document.store.json
}

module "server" {
  source = "./server"
  count  = var.server == null ? 0 : 1

  name          = var.name
  policy_arns   = { store = aws_iam_policy.store.arn, backup = aws_iam_policy.backup.arn }
  ssh_key       = var.server.ssh_key
  ssh_from      = var.server.ssh_from
  instance_type = var.server.instance_type
  disk_size     = var.server.disk_size
}

locals {
  environment = {
    AWS_REGION                = data.aws_region.current.region
    AWS_ENDPOINT_URL_DYNAMODB = "https://dynamodb.${data.aws_region.current.region}.amazonaws.com"
    REVOKED_TOKENS_TABLE      = aws_dynamodb_table.revoked_tokens.name
    UPLOADS_BUCKET            = aws_s3_bucket.uploads.bucket
  }
}

output "environment" {
  description = "Variables for the store"
  value       = local.environment
}

output "address" {
  description = "Where the name of the shop has to lead"
  value       = one(module.server[*].address)
}

output "inventory" {
  description = "A start for deploy/ansible/inventory.yml"
  value = var.server == null ? null : yamlencode({
    shop = {
      hosts = { (one(module.server[*].address)) = { ansible_user = "admin" } }
      vars = {
        # Without keys, the store uses the role of the machine.
        shop_settings = merge(local.environment, {
          HOST = var.server.host, AWS_ACCESS_KEY_ID = "", AWS_SECRET_ACCESS_KEY = ""
        })
        backup_settings = {
          BACKUP_BUCKET = aws_s3_bucket.backups.bucket, AWS_REGION = data.aws_region.current.region
        }
      }
    }
  })
}

output "policy_arn" {
  description = "To attach to the role or the user that the store runs as"
  value       = aws_iam_policy.store.arn
}

output "allowed_actions" {
  value = sort(flatten(data.aws_iam_policy_document.store.statement[*].actions))
}
