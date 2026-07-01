# Dedicated /var/log volume for an Ubuntu host (AWS example).
#
# This provisions a SEPARATE EBS volume for logs and attaches it to the
# instance. The formatting + mount happens on first boot via cloud-init
# (see ../cloud-init/log-volume.yaml, passed as user_data below).
#
# The point: the log partition is part of the machine's DEFINITION, so every
# host built from this config is born with it. No hand-carving on box #47.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "log_volume_size_gb" {
  description = "Size of the dedicated /var/log volume. See sizing table in README."
  type        = number
  default     = 20
}

variable "availability_zone" {
  type    = string
  default = "us-east-1a"
}

variable "ubuntu_ami" {
  description = "Ubuntu 22.04/24.04 AMI id for your region."
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t3.medium"
}

# --- The instance -----------------------------------------------------------

resource "aws_instance" "app" {
  ami               = var.ubuntu_ami
  instance_type     = var.instance_type
  availability_zone = var.availability_zone

  # Feed the cloud-init config so /var/log is mounted on first boot.
  user_data = file("${path.module}/../cloud-init/log-volume.yaml")

  tags = {
    Name = "app-with-isolated-logs"
  }
}

# --- The dedicated log volume ----------------------------------------------

resource "aws_ebs_volume" "logs" {
  availability_zone = var.availability_zone
  size              = var.log_volume_size_gb
  type              = "gp3"

  tags = {
    Name    = "app-var-log"
    Purpose = "isolated-var-log"
  }
}

resource "aws_volume_attachment" "logs" {
  # /dev/sdf commonly surfaces as /dev/nvme1n1 on Nitro instances — the
  # cloud-init config resolves the device by size to stay robust to naming.
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.logs.id
  instance_id = aws_instance.app.id
}

output "instance_id" {
  value = aws_instance.app.id
}
