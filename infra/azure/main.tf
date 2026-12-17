data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  lower   = true
  upper   = false
  numeric = true
  special = false
}

locals {
  resource_group_name  = "${var.name_prefix}-rg"
  vnet_name            = "${var.name_prefix}-vnet"
  public_subnet_name   = "${var.name_prefix}-public-subnet"
  private_subnet_name  = "${var.name_prefix}-private-subnet"
  public_nsg_name      = "${var.name_prefix}-public-nsg"
  private_nsg_name     = "${var.name_prefix}-private-nsg"
  vm_name              = "${var.name_prefix}-vm"
  nic_name             = "${var.name_prefix}-nic"
  public_ip_name       = "${var.name_prefix}-pip"
  os_disk_name         = "${var.name_prefix}-osdisk"
  data_disk_name       = "${var.name_prefix}-data"
  snapshot_name        = "${var.name_prefix}-data-baseline"
  storage_account_name = "${var.storage_account_prefix}${random_string.suffix.result}"
  data_disk_lun        = 10

  # The deploying principal needs blob data access both to create the private
  # container with Entra ID (Shared Key is disabled) and to upload/download and
  # issue user-delegation SAS tokens during the demonstration.
  deployer_object_id = data.azurerm_client_config.current.object_id

  # Storage firewall allow-list: only the admin workstation CIDRs and the VM's
  # static public IP. Azure Storage ip_rules accept a bare IPv4 address or a
  # prefix of /0../30, so strip /32 from the single-host values.
  storage_ip_rules = distinct(compact([
    trimsuffix(var.ssh_allowed_cidr, "/32"),
    trimsuffix(var.app_allowed_cidr, "/32"),
    azurerm_public_ip.vm.ip_address,
  ]))

  tags = merge(
    {
      project     = "CloudVault"
      course      = "CSE363"
      managed_by  = "terraform"
      environment = "demo"
    },
    var.tags,
  )
}

resource "azurerm_resource_group" "this" {
  name     = local.resource_group_name
  location = var.location
  tags     = local.tags
}

# ---------------------------------------------------------------------------
# Networking: VNet, public/private subnets, NSGs, public IP, NIC
# ---------------------------------------------------------------------------

resource "azurerm_virtual_network" "this" {
  name                = local.vnet_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_address_space]
  tags                = local.tags
}

resource "azurerm_subnet" "public" {
  name                 = local.public_subnet_name
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.public_subnet_prefix]

  # Lets the VM reach Blob Storage through the Azure backbone without relying
  # on its public IP for storage firewall access.
  service_endpoint {
    service = "Microsoft.Storage"
  }
}

resource "azurerm_subnet" "private" {
  name                 = local.private_subnet_name
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.private_subnet_prefix]
}

resource "azurerm_network_security_group" "public" {
  name                = local.public_nsg_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags

  security_rule {
    name                       = "AllowSshFromAdminCidr"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.ssh_allowed_cidr
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "AllowCloudVaultFromAdminCidr"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "8080"
    source_address_prefix      = var.app_allowed_cidr
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "DenyAllOtherInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_security_group" "private" {
  name                = local.private_nsg_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags

  security_rule {
    name                       = "AllowVnetInbound"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "DenyInternetInbound"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "DenyAllOtherInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "public" {
  subnet_id                 = azurerm_subnet.public.id
  network_security_group_id = azurerm_network_security_group.public.id
}

resource "azurerm_subnet_network_security_group_association" "private" {
  subnet_id                 = azurerm_subnet.private.id
  network_security_group_id = azurerm_network_security_group.private.id
}

resource "azurerm_public_ip" "vm" {
  name                = local.public_ip_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_network_interface" "vm" {
  name                = local.nic_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.public.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm.id
  }
}

# ---------------------------------------------------------------------------
# Compute: Ubuntu 24.04 VM + persistent data disk + baseline snapshot
# ---------------------------------------------------------------------------

resource "azurerm_linux_virtual_machine" "this" {
  name                            = local.vm_name
  location                        = azurerm_resource_group.this.location
  resource_group_name             = azurerm_resource_group.this.name
  size                            = var.vm_size
  admin_username                  = var.admin_username
  network_interface_ids           = [azurerm_network_interface.vm.id]
  disable_password_authentication = true
  tags                            = local.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    name                 = local.os_disk_name
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = var.vm_image_publisher
    offer     = var.vm_image_offer
    sku       = var.vm_image_sku
    version   = var.vm_image_version
  }

  custom_data = base64encode(templatefile("${path.module}/cloud-init.yaml.tftpl", {
    admin_username = var.admin_username
    data_disk_lun  = local.data_disk_lun
  }))
}

resource "azurerm_managed_disk" "data" {
  name                 = local.data_disk_name
  location             = azurerm_resource_group.this.location
  resource_group_name  = azurerm_resource_group.this.name
  storage_account_type = var.data_disk_storage_account_type
  create_option        = "Empty"
  disk_size_gb         = var.data_disk_size_gb
  tags                 = local.tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  managed_disk_id    = azurerm_managed_disk.data.id
  virtual_machine_id = azurerm_linux_virtual_machine.this.id
  lun                = local.data_disk_lun
  caching            = "None"
}

# Baseline snapshot created with Terraform. On-demand post-upload snapshots and
# recovery drills are performed with Azure CLI in the deployment runbook.
resource "azurerm_snapshot" "baseline" {
  name                = local.snapshot_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  create_option       = "Copy"
  source_uri          = azurerm_managed_disk.data.id
  tags                = local.tags

  depends_on = [azurerm_virtual_machine_data_disk_attachment.data]
}

# ---------------------------------------------------------------------------
# Storage: StorageV2 account with firewall deny-by-default + private container
# ---------------------------------------------------------------------------

resource "azurerm_storage_account" "this" {
  name                            = local.storage_account_name
  resource_group_name             = azurerm_resource_group.this.name
  location                        = azurerm_resource_group.this.location
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = var.storage_replication_type
  access_tier                     = "Hot"
  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  public_network_access           = "Enabled"
  tags                            = local.tags

  network_rules {
    default_action             = "Deny"
    ip_rules                   = local.storage_ip_rules
    virtual_network_subnet_ids = [azurerm_subnet.public.id]
  }
}

# ---------------------------------------------------------------------------
# RBAC: least-privilege blob data-plane roles
# ---------------------------------------------------------------------------

# The deploying/operator principal gets Blob data access scoped to this one
# storage account. This covers container creation via Entra ID (Shared Key is
# disabled), blob upload/download, and user-delegation SAS generation.
resource "azurerm_role_assignment" "deployer_blob_contributor" {
  name                 = uuidv5("url", "${azurerm_storage_account.this.id}/Storage Blob Data Contributor/${local.deployer_object_id}")
  scope                = azurerm_storage_account.this.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = local.deployer_object_id
}

# RBAC propagation can lag behind creation of the role assignment.
resource "time_sleep" "wait_for_blob_rbac" {
  depends_on      = [azurerm_role_assignment.deployer_blob_contributor]
  create_duration = "60s"
}

resource "azurerm_storage_container" "blobs" {
  name                  = var.storage_container_name
  storage_account_id    = azurerm_storage_account.this.id
  container_access_type = "private"

  depends_on = [time_sleep.wait_for_blob_rbac]
}

# The VM's system-assigned managed identity can read/write blobs in this
# container only. It has no storage account key or control-plane access.
resource "azurerm_role_assignment" "vm_blob_contributor" {
  name                             = uuidv5("url", "${azurerm_storage_container.blobs.id}/Storage Blob Data Contributor/${azurerm_linux_virtual_machine.this.identity[0].principal_id}")
  scope                            = azurerm_storage_container.blobs.id
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azurerm_linux_virtual_machine.this.identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}
