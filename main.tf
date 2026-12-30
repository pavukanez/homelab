terraform {
  required_version = ">= 1.10"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.66"
    }
  }

  backend "s3" {
    bucket       = "pavukanez-homelab"
    key          = "proxmox/k8s/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "proxmox" {
  endpoint  = "https://192.168.1.10:8006/"
  api_token = var.proxmox_api_token
  insecure  = true

  ssh {
    agent    = true
    username = "root"
  }
}

variable "proxmox_api_token" {
  type      = string
  sensitive = true
}

locals {
  vms = {
    "k8s-cp-3" = { id = 103, node = "pve3", cores = 2, mem = 4096, disk = 32, ip = "192.168.1.23/24" }
    "k8s-w-3"  = { id = 203, node = "pve3", cores = 4, mem = 10240, disk = 64, ip = "192.168.1.33/24" }
  }

  # Automatically finds unique nodes from your vms map (e.g., ["pve3"])
  target_nodes = toset([for vm in values(local.vms) : vm.node])
}

moved {
  from = proxmox_virtual_environment_download_file.ubuntu_cloud_image
  to   = proxmox_download_file.ubuntu_cloud_image
}

# Downloads the Ubuntu 24.04 cloud image directly to each target hypervisor
resource "proxmox_download_file" "ubuntu_cloud_image" {
  for_each     = local.target_nodes
  content_type = "iso"
  datastore_id = "local"
  node_name    = each.key
  url          = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
}

resource "proxmox_virtual_environment_vm" "k8s_nodes" {
  for_each  = local.vms
  name      = each.key
  node_name = each.value.node
  vm_id     = each.value.id

  agent {
    enabled = true
  }

  cpu {
    cores = each.value.cores
  }

  memory {
    dedicated = each.value.mem
  }

  disk {
    datastore_id = "local-lvm"
    file_id      = proxmox_download_file.ubuntu_cloud_image[each.value.node].id
    interface    = "scsi0"
    size         = each.value.disk
  }

  initialization {
    ip_config {
      ipv4 {
        address = each.value.ip
        gateway = "192.168.1.1"
      }
    }
    dns {
      servers = ["1.1.1.1"]
    }
    user_account {
      username = "ubuntu"
      keys     = [file("~/.ssh/id_ed25519.pub")]
    }
  }

  network_device {
    bridge = "vmbr0"
  }
}
