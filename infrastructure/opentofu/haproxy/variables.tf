variable "proxmox_endpoint" {
  type        = string
  description = "Proxmox VE API endpoint URL"
}

variable "proxmox_api_token" {
  type        = string
  description = "Proxmox API token in user@realm!token=secret format"
  sensitive   = true
}

variable "proxmox_insecure" {
  type        = bool
  description = "Skip Proxmox API TLS certificate verification"
  default     = true
}

variable "proxmox_ssh_username" {
  type        = string
  description = "SSH user used by the Proxmox provider"
  default     = "terraform"
}

variable "proxmox_ssh_password" {
  type        = string
  description = "SSH password used by the Proxmox provider"
  sensitive   = true
}

variable "haproxy_vms" {
  type = map(object({
    name          = string
    node          = string
    vmid          = number
    ipv4_address  = string
    mac_address   = string
    vrrp_priority = number
  }))
  description = "Two HAProxy VMs using the former left and right Talos worker external identities"
  default = {
    left = {
      name          = "haproxy-left"
      node          = "se350-left"
      vmid          = 127
      ipv4_address  = "10.40.0.17"
      mac_address   = "BC:24:11:40:0B:01"
      vrrp_priority = 150
    }
    right = {
      name          = "haproxy-right"
      node          = "se350-right"
      vmid          = 128
      ipv4_address  = "10.40.0.18"
      mac_address   = "BC:24:11:C4:44:0B"
      vrrp_priority = 100
    }
  }
}

variable "floating_ipv4_address" {
  type        = string
  description = "Floating IPv4 address owned by the active HAProxy VM"
  default     = "10.40.0.20"
}

variable "k3s_automation_phone_nodes" {
  type        = map(string)
  description = "Tailnet addresses of the two phones running the k3s ingress bridge"
  default = {
    phone1 = "100.64.0.2"
    phone2 = "100.64.0.13"
  }
}

variable "vm_cores" {
  type        = number
  description = "Number of vCPUs for each HAProxy VM"
  default     = 1
}

variable "vm_memory" {
  type        = number
  description = "Dedicated memory in MiB for each HAProxy VM"
  default     = 512
}

variable "vm_disk_size" {
  type        = number
  description = "System disk size in GiB for each HAProxy VM"
  default     = 4
}

variable "vm_datastore_id" {
  type        = string
  description = "Proxmox datastore for VM and EFI disks"
  default     = "local-lvm"
}

variable "image_datastore_id" {
  type        = string
  description = "Proxmox datastore with import content enabled"
  default     = "local"
}

variable "cloud_init_datastore_id" {
  type        = string
  description = "Proxmox datastore with snippets enabled"
  default     = "local"
}

variable "network_bridge" {
  type        = string
  description = "Proxmox bridge for the external 10.40.0.0/24 network"
  default     = "external"
}

variable "network_prefix_length" {
  type        = number
  description = "IPv4 prefix length for the external network"
  default     = 24
}

variable "vm_ipv4_gateway" {
  type        = string
  description = "Default IPv4 gateway on the external network"
  default     = "10.40.0.1"
}

variable "vm_dns_servers" {
  type        = list(string)
  description = "Public DNS resolvers for HAProxy VM bootstrap on isolated VLAN40"
  default = [
    "10.40.0.1",
    # "1.1.1.1",
    # "9.9.9.9",
  ]
}

variable "traefik_ip" {
  type        = string
  description = "Internal MetalLB address used by the Traefik service"
  default     = "10.30.0.200"
}

variable "traefik_tcp_ports" {
  type        = list(number)
  description = "Traefik TCP entrypoint ports forwarded by HAProxy"
  default = [
    443,  # LAN and VPN HTTPS
    9443, # HTTPS forwarded from the Azure edge
    # 636, # LDAPS for Jellyfin
  ]
}

variable "mail_backend_nodes" {
  type        = map(string)
  description = "Talos workers hosting local Stalwart endpoints for source-preserving NodePort forwarding"
  default = {
    left  = "10.30.0.17"
    right = "10.30.0.18"
  }
}

variable "mail_node_ports" {
  type        = map(number)
  description = "Stable Stalwart proxy Service NodePorts keyed by public mail port"
  default = {
    "25"   = 30025
    "465"  = 30465
    "587"  = 30587
    "993"  = 30993
    "4190" = 30190
  }
}

variable "mail_tcp_ports" {
  type        = list(number)
  description = "Mail TCP ports forwarded by the home HAProxy VMs"
  default = [
    25,
    465,
    587,
    993,
    4190,
  ]
}

variable "timezone" {
  type        = string
  description = "Timezone configured by cloud-init"
  default     = "America/Denver"
}

variable "ssh_public_keys" {
  type        = list(string)
  description = "SSH public keys authorized for the alpine user"
}

variable "headscale_auth_key" {
  type        = string
  description = "Headscale pre-authentication key used when provisioning a replacement HAProxy VM"
  sensitive   = true
}

variable "headscale_hostname" {
  type        = string
  description = "Headscale control-plane hostname resolved directly inside the home network"
  default     = "vpn.antblu.net"
}

variable "headscale_ipv4_address" {
  type        = string
  description = "Internal Traefik address used to avoid a Tailscale-dependent public bootstrap path"
  default     = "10.30.0.200"
}

variable "alpine_cloud_image_url" {
  type        = string
  description = "Pinned official Alpine GenericCloud BIOS cloud-init image"
  default     = "https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/cloud/generic_alpine-3.24.1-x86_64-bios-cloudinit-r0.qcow2"
}

variable "alpine_cloud_image_file_name" {
  type        = string
  description = "File name used for the Alpine cloud image in Proxmox"
  default     = "generic_alpine-3.24.1-x86_64-bios-cloudinit-r0.qcow2"
}
