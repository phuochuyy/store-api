# One machine for the whole shop, in a network of its own. The image comes from deploy/packer, and deploy/ansible runs
# the shop on it.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws" }
  }
}

variable "name" { type = string }
variable "policy_arns" { type = map(string) }
variable "instance_type" { type = string }
variable "disk_size" { type = number }
variable "ssh_key" { type = string }
variable "ssh_from" { type = list(string) }

data "aws_ami" "machine" {
  owners      = ["self"]
  most_recent = true

  filter {
    name   = "name"
    values = ["store-api-*"]
  }
}

resource "aws_vpc" "this" {
  cidr_block = "10.20.0.0/16"
  tags       = { Name = var.name }
}

resource "aws_subnet" "this" {
  vpc_id     = aws_vpc.this.id
  cidr_block = "10.20.0.0/24"
  tags       = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

resource "aws_route_table" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table_association" "this" {
  subnet_id      = aws_subnet.this.id
  route_table_id = aws_route_table.this.id
}

resource "aws_security_group" "this" {
  name        = var.name
  description = "HTTP and HTTPS for everybody, SSH for few"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = var.name }
}

# Port 80 leads to HTTPS, and proves to whom the name belongs when the certificate is made.
resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.this.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  for_each          = toset(var.ssh_from)
  security_group_id = aws_security_group.this.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.this.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# With this role, no key of AWS has to be on the machine.
resource "aws_iam_role" "this" {
  name = "${var.name}-server"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "this" {
  for_each   = var.policy_arns
  role       = aws_iam_role.this.name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "this" {
  name = "${var.name}-server"
  role = aws_iam_role.this.name
}

resource "aws_key_pair" "this" {
  key_name   = var.name
  public_key = var.ssh_key
}

resource "aws_instance" "this" {
  ami                     = data.aws_ami.machine.id
  instance_type           = var.instance_type
  subnet_id               = aws_subnet.this.id
  vpc_security_group_ids  = [aws_security_group.this.id]
  iam_instance_profile    = aws_iam_instance_profile.this.name
  key_name                = aws_key_pair.this.key_name
  disable_api_termination = true
  tags                    = { Name = var.name }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.disk_size
    encrypted   = true
  }

  # Version 2 only. The second hop is the one from the network of Docker into a container.
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # The databases are on its disk, so a new image must not replace it, and neither must anything else.
  lifecycle {
    ignore_changes  = [ami]
    prevent_destroy = true
  }
}

# Stays the same when the machine is stopped.
resource "aws_eip" "this" {
  instance = aws_instance.this.id
  domain   = "vpc"
  tags     = { Name = var.name }
}

output "address" {
  value = aws_eip.this.public_ip
}
