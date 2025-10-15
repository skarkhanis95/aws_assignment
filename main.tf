terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# ---------------------------------------
# Data sources
# ---------------------------------------
data "aws_availability_zones" "available" {
  state = "available"
}

# Amazon Linux 2023 (x86_64) official AMI
data "aws_ami" "al2023" {
  owners      = ["137112412989"] # Amazon
  most_recent = true
  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

# ---------------------------------------
# Locals & key handling
# ---------------------------------------
locals {
  az            = var.az != "" ? var.az : data.aws_availability_zones.available.names[0]
  common_tags = {
    Environment = "Lab"
    Assignment  = "VPC-Ansible"
    Owner       = var.owner
    Roll        = var.roll
  }
  use_generated_key   = var.key_name == "" && var.public_key != ""
  key_name_effective  = local.use_generated_key ? aws_key_pair.generated[0].key_name : var.key_name
}

resource "aws_key_pair" "generated" {
  count      = local.use_generated_key ? 1 : 0
  key_name   = "${var.name_prefix}-key"
  public_key = var.public_key
  tags       = local.common_tags
}

# ---------------------------------------
# Networking
# ---------------------------------------
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = merge(local.common_tags, { Name = "${var.name_prefix}-vpc" })
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.common_tags, { Name = "${var.name_prefix}-igw" })
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = true
  tags                    = merge(local.common_tags, { Name = "${var.name_prefix}-public-subnet" })
}

resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.private_subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = false
  tags                    = merge(local.common_tags, { Name = "${var.name_prefix}-private-subnet" })
}

# NAT in public subnet
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = merge(local.common_tags, { Name = "${var.name_prefix}-nat-eip" })
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  tags          = merge(local.common_tags, { Name = "${var.name_prefix}-nat" })
  depends_on    = [aws_internet_gateway.igw]
}

# Route tables
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.common_tags, { Name = "${var.name_prefix}-public-rt" })
}

resource "aws_route" "public_igw" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.igw.id
}

resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.common_tags, { Name = "${var.name_prefix}-private-rt" })
}

resource "aws_route" "private_nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.nat.id
}

resource "aws_route_table_association" "private_assoc" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

# ---------------------------------------
# Security Groups (no inline rules)
# ---------------------------------------
resource "aws_security_group" "jump" {
  name        = "${var.name_prefix}-sg-jump"
  description = "Jump host SG"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.common_tags, { Name = "${var.name_prefix}-sg-jump" })
}

resource "aws_vpc_security_group_egress_rule" "jump_all" {
  security_group_id = aws_security_group.jump.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "jump_ssh_from_admin" {
  security_group_id = aws_security_group.jump.id
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.allowed_ssh_cidr
  description       = "SSH from admin"
}

resource "aws_security_group" "private" {
  name        = "${var.name_prefix}-sg-private"
  description = "Private host SG"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.common_tags, { Name = "${var.name_prefix}-sg-private" })
}

resource "aws_vpc_security_group_egress_rule" "private_all" {
  security_group_id = aws_security_group.private.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "private_ssh_from_jump" {
  security_group_id            = aws_security_group.private.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
  referenced_security_group_id = aws_security_group.jump.id
  description                  = "SSH from jump"
}

resource "aws_security_group" "web" {
  name        = "${var.name_prefix}-sg-web"
  description = "Web server SG"
  vpc_id      = aws_vpc.this.id
  tags        = merge(local.common_tags, { Name = "${var.name_prefix}-sg-web" })
}

resource "aws_vpc_security_group_egress_rule" "web_all" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "web_http_world" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
  description       = "HTTP from world"
}

resource "aws_vpc_security_group_ingress_rule" "web_ssh_from_private" {
  security_group_id            = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
  referenced_security_group_id = aws_security_group.private.id
  description                  = "SSH from private (Ansible)"
}

# ---------------------------------------
# EC2 Instances
# ---------------------------------------
resource "aws_instance" "jump" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.jump.id]
  key_name                    = local.key_name_effective

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-jump"
    Role = "jump"
  })
}

resource "aws_instance" "private_ansible" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.private.id]
  key_name               = local.key_name_effective

  user_data                   = var.bootstrap_private ? file("${path.module}/cloud-init/private-ansible.yaml") : null
  user_data_replace_on_change = true

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-private-ansible"
    Role = "private-ansible"
  })
}

resource "aws_instance" "web" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.web.id]
  key_name                    = local.key_name_effective

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-web"
    Role = "web"
  })
}

# ---------------------------------------
# Useful Outputs
# ---------------------------------------
output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_id" {
  value = aws_subnet.public.id
}

output "private_subnet_id" {
  value = aws_subnet.private.id
}

output "jump_public_ip" {
  value = aws_instance.jump.public_ip
}

output "web_public_ip" {
  value = aws_instance.web.public_ip
}

output "web_private_ip" {
  value = aws_instance.web.private_ip
}

output "private_ansible_private_ip" {
  value = aws_instance.private_ansible.private_ip
}

output "inventory_example" {
  description = "Copy this to inventory.ini on the private host"
  value       = <<EOT
[web]
${aws_instance.web.private_ip} ansible_user=ec2-user
EOT
}
