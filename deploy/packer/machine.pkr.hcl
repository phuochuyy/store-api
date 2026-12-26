# An image of a machine that is ready for the shop: qemu.machine is a qcow2 file, for KVM and whatever else starts from
# one, amazon-ebs.machine an AMI in the account and the region of the environment.
# docs/operations.md, "Virtual machine", says how to use it.

packer {
  required_version = ">= 1.11"

  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "~> 1.8"
    }
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = "~> 1.1"
    }
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = "~> 1.1"
    }
  }
}

variable "output" {
  description = "The folder for the image. It must not exist."
  type        = string
  default     = "../../tmp/machine"
}

locals {
  debian = "https://cloud.debian.org/images/cloud/trixie/latest"
  # Only while the image is made. Nobody can sign in with it afterwards.
  password = uuidv4()
}

source "qemu" "machine" {
  # Debian's image for clouds, with all updates so far
  iso_url      = "${local.debian}/debian-13-genericcloud-amd64.qcow2"
  iso_checksum = "file:${local.debian}/SHA512SUMS"
  disk_image   = true

  output_directory = var.output
  vm_name          = "store-api.qcow2"
  format           = "qcow2"
  disk_size        = "20G" # what it can grow to. The file only has what is used
  disk_discard     = "unmap"
  disk_compression = true

  accelerator = "kvm"
  cpu_model   = "host"
  cpus        = 2
  memory      = 2048
  headless    = true

  # cloud-init finds its instructions at the address in the serial number.
  http_content = {
    "/meta-data" = ""
    "/user-data" = <<-EOT
      #cloud-config
      password: ${local.password}
      chpasswd: { expire: false }
      ssh_pwauth: true
    EOT
  }
  qemuargs = [["-smbios", "type=1,serial=ds=nocloud;s=http://{{ .HTTPIP }}:{{ .HTTPPort }}/"]]

  boot_wait        = "5s"
  ssh_username     = "debian"
  ssh_password     = local.password
  shutdown_command = "sudo shutdown -P now"
}

# deploy/terraform looks for the newest image with such a name.
source "amazon-ebs" "machine" {
  ami_name      = "store-api-${formatdate("YYYYMMDDhhmmss", timestamp())}"
  instance_type = "t3.small"
  ssh_username  = "admin"
  # Only this machine can reach it meanwhile.
  temporary_security_group_source_public_ip = true
  tags                                      = { Project = "store-api" }
  run_tags                                  = { Project = "store-api" }

  source_ami_filter {
    owners      = ["136693071363"] # Debian: https://wiki.debian.org/Cloud/AmazonEC2Image
    most_recent = true
    filters     = { name = "debian-13-amd64-*" }
  }

  metadata_options {
    http_tokens = "required"
  }
}

build {
  sources = ["source.qemu.machine", "source.amazon-ebs.machine"]

  provisioner "ansible" {
    playbook_file    = "../ansible/machine.yml"
    user             = "debian"
    ansible_env_vars = ["ANSIBLE_CONFIG=../ansible/ansible.cfg"]
  }

  # Every machine that starts from the image gets its own keys and its own user from cloud-init.
  provisioner "shell" {
    inline = [
      "sudo usermod --password '!' ${build.User}",
      "sudo rm -f /etc/ssh/ssh_host_* /etc/ssh/sshd_config.d/50-cloud-init.conf",
      "rm -f ~/.ssh/authorized_keys",
      "sudo apt-get clean",
      "sudo cloud-init clean --logs --seed --machine-id",
      "sudo fstrim --all",
    ]
  }
}
