variable "subscription_id" {
  description = "Optional Azure subscription ID. Leave null to use the subscription selected by the Azure CLI or ARM_SUBSCRIPTION_ID. Never commit a real subscription ID."
  type        = string
  default     = null

  validation {
    condition     = var.subscription_id == null || can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "subscription_id must be null or a valid GUID."
  }
}

variable "location" {
  description = "Azure region. The current Azure for Students subscription policy allows only these five regions; Denmark East is the only one listing low-cost B-series VMs."
  type        = string
  default     = "denmarkeast"

  validation {
    condition     = contains(["denmarkeast", "switzerlandnorth", "norwayeast", "uaenorth", "belgiumcentral"], var.location)
    error_message = "location must be one of the regions allowed by the subscription's Allowed resource deployment regions policy: denmarkeast, switzerlandnorth, norwayeast, uaenorth, or belgiumcentral."
  }
}

variable "name_prefix" {
  description = "Prefix for CloudVault resource names."
  type        = string
  default     = "cloudvault"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,14}$", var.name_prefix))
    error_message = "name_prefix must be 3-15 characters, start with a lowercase letter, and contain only lowercase letters, digits, and hyphens."
  }
}

variable "tags" {
  description = "Additional tags to apply to created resources."
  type        = map(string)
  default     = {}
}

variable "admin_username" {
  description = "Local administrator username for SSH access to the Linux VM."
  type        = string
  default     = "azureuser"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,31}$", var.admin_username))
    error_message = "admin_username must start with a lowercase letter, be at most 32 characters, and contain only lowercase letters, digits, and hyphens."
  }
}

variable "ssh_public_key" {
  description = "SSH public key installed for admin_username. Pass it through TF_VAR_ssh_public_key; never pass a private key."
  type        = string
  sensitive   = false

  validation {
    condition     = length(trimspace(var.ssh_public_key)) > 0
    error_message = "ssh_public_key must not be empty."
  }
}

variable "ssh_allowed_cidr" {
  description = "Single IPv4 CIDR allowed to reach TCP/22. Use your workstation public IP as a /32. 0.0.0.0/0 is rejected."
  type        = string

  validation {
    condition     = can(cidrhost(var.ssh_allowed_cidr, 0)) && !endswith(var.ssh_allowed_cidr, "/0") && var.ssh_allowed_cidr != "0.0.0.0/0"
    error_message = "ssh_allowed_cidr must be a valid CIDR and must not be 0.0.0.0/0 (use your workstation IP as a /32)."
  }
}

variable "app_allowed_cidr" {
  description = "Single IPv4 CIDR allowed to reach CloudVault on TCP/8080. Use your workstation public IP as a /32. 0.0.0.0/0 is rejected."
  type        = string

  validation {
    condition     = can(cidrhost(var.app_allowed_cidr, 0)) && !endswith(var.app_allowed_cidr, "/0") && var.app_allowed_cidr != "0.0.0.0/0"
    error_message = "app_allowed_cidr must be a valid CIDR and must not be 0.0.0.0/0 (use your workstation IP as a /32)."
  }
}

variable "vnet_address_space" {
  description = "Address space for the CloudVault virtual network."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_address_space, 0))
    error_message = "vnet_address_space must be a valid CIDR."
  }
}

variable "public_subnet_prefix" {
  description = "CIDR for the public subnet that hosts the CloudVault VM. Must be inside vnet_address_space and must not overlap the private subnet."
  type        = string
  default     = "10.20.1.0/24"

  validation {
    condition     = can(cidrhost(var.public_subnet_prefix, 0))
    error_message = "public_subnet_prefix must be a valid CIDR."
  }
}

variable "private_subnet_prefix" {
  description = "CIDR for the reserved private subnet. Must be inside vnet_address_space and must not overlap the public subnet."
  type        = string
  default     = "10.20.2.0/24"

  validation {
    condition     = can(cidrhost(var.private_subnet_prefix, 0))
    error_message = "private_subnet_prefix must be a valid CIDR."
  }
}

variable "vm_size" {
  description = "Azure VM size. Standard_B1ms (1 vCPU, 2 GiB) is the smallest practical B-series size for Docker plus CloudVault."
  type        = string
  default     = "Standard_B1ms"

  validation {
    condition     = can(regex("^Standard_[A-Za-z0-9_]+$", var.vm_size))
    error_message = "vm_size must be a valid Azure Standard_* VM size name."
  }
}

variable "vm_image_publisher" {
  description = "Marketplace image publisher for the VM OS disk."
  type        = string
  default     = "Canonical"
}

variable "vm_image_offer" {
  description = "Marketplace image offer for the VM OS disk."
  type        = string
  default     = "ubuntu-24_04-lts"
}

variable "vm_image_sku" {
  description = "Marketplace image SKU for the VM OS disk."
  type        = string
  default     = "server"
}

variable "vm_image_version" {
  description = "Pinned Ubuntu 24.04 LTS image version available in Denmark East on 2026-12-17. Update if deploying later and this version is unavailable."
  type        = string
  default     = "24.04.202612110"
}

variable "os_disk_size_gb" {
  description = "Size of the VM OS managed disk in GiB. Azure's Ubuntu default is 30 GiB."
  type        = number
  default     = 30

  validation {
    condition     = var.os_disk_size_gb >= 30 && var.os_disk_size_gb <= 1024
    error_message = "os_disk_size_gb must be between 30 and 1024 GiB."
  }
}

variable "data_disk_size_gb" {
  description = "Size of the persistent CloudVault data managed disk in GiB. 32 GiB is the smallest Standard SSD (E4) tier."
  type        = number
  default     = 32

  validation {
    condition     = var.data_disk_size_gb >= 32 && var.data_disk_size_gb <= 4096
    error_message = "data_disk_size_gb must be between 32 and 4096 GiB."
  }
}

variable "data_disk_storage_account_type" {
  description = "Managed disk SKU for the CloudVault data disk."
  type        = string
  default     = "StandardSSD_LRS"

  validation {
    condition     = contains(["StandardSSD_LRS", "Standard_LRS", "Premium_LRS"], var.data_disk_storage_account_type)
    error_message = "data_disk_storage_account_type must be StandardSSD_LRS, Standard_LRS, or Premium_LRS."
  }
}

variable "storage_account_prefix" {
  description = "Lowercase alphanumeric prefix for the globally unique storage account name. A random 6-character suffix is appended."
  type        = string
  default     = "cloudvault"

  validation {
    condition     = can(regex("^[a-z0-9]{3,16}$", var.storage_account_prefix))
    error_message = "storage_account_prefix must be 3-16 lowercase letters or digits."
  }
}

variable "storage_replication_type" {
  description = "Storage account replication. LRS is the lowest-cost option for a short demonstration."
  type        = string
  default     = "LRS"

  validation {
    condition     = contains(["LRS", "ZRS", "GRS", "GZRS", "RAGRS", "RAGZRS"], var.storage_replication_type)
    error_message = "storage_replication_type must be one of LRS, ZRS, GRS, GZRS, RAGRS, or RAGZRS."
  }
}

variable "storage_container_name" {
  description = "Name of the private Blob container."
  type        = string
  default     = "cloudvault-blobs"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.storage_container_name))
    error_message = "storage_container_name must be 3-63 lowercase letters, digits, or hyphens, and start and end with a letter or digit."
  }
}
