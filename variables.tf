variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-south-1"
}

variable "name_prefix" {
  description = "Prefix for resource names"
  type        = string
  default     = "vpc-ansible-lab"
}

variable "owner" {
  description = "Owner tag value (e.g., your name)"
  type        = string
}

variable "roll" {
  description = "Roll number tag"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Public subnet CIDR"
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  description = "Private subnet CIDR"
  type        = string
  default     = "10.0.2.0/24"
}

variable "az" {
  description = "Availability Zone (leave blank to auto-pick first)"
  type        = string
  default     = ""
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "allowed_ssh_cidr" {
  description = "Your public IP in CIDR for jump host SSH access"
  type        = string
  default     = "0.0.0.0/0" # change to YOUR.IP/32
}

variable "key_name" {
  description = "Existing EC2 key pair name (leave empty if providing public_key)"
  type        = string
  default     = ""
}

variable "public_key" {
  description = "Public key material for creating a new key pair if key_name is empty"
  type        = string
  default     = ""
  sensitive   = true
}

variable "bootstrap_private" {
  description = "Install Ansible automatically on private instance via cloud-init"
  type        = bool
  default     = true
}
