output "resource_group_name" {
  description = "Name of the CloudVault resource group."
  value       = azurerm_resource_group.this.name
}

output "location" {
  description = "Azure region used for the deployment."
  value       = azurerm_resource_group.this.location
}

output "vm_name" {
  description = "CloudVault Linux VM name."
  value       = azurerm_linux_virtual_machine.this.name
}

output "vm_size" {
  description = "CloudVault Linux VM size."
  value       = azurerm_linux_virtual_machine.this.size
}

output "vm_public_ip" {
  description = "Static public IP address of the CloudVault VM."
  value       = azurerm_public_ip.vm.ip_address
}

output "vm_private_ip" {
  description = "Private IP address of the CloudVault VM in the public subnet."
  value       = azurerm_network_interface.vm.ip_configuration[0].private_ip_address
}

output "ssh_command" {
  description = "SSH command for the VM. Only the configured ssh_allowed_cidr can connect."
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.vm.ip_address}"
}

output "cloudvault_url" {
  description = "CloudVault URL reachable only from the configured app_allowed_cidr."
  value       = "http://${azurerm_public_ip.vm.ip_address}:8080"
}

output "vnet_name" {
  description = "Virtual network name."
  value       = azurerm_virtual_network.this.name
}

output "vnet_address_space" {
  description = "Virtual network address space."
  value       = azurerm_virtual_network.this.address_space
}

output "public_subnet_name" {
  description = "Public subnet name that hosts the VM."
  value       = azurerm_subnet.public.name
}

output "public_subnet_prefix" {
  description = "Public subnet CIDR."
  value       = azurerm_subnet.public.address_prefixes[0]
}

output "private_subnet_name" {
  description = "Reserved private subnet name."
  value       = azurerm_subnet.private.name
}

output "private_subnet_prefix" {
  description = "Private subnet CIDR."
  value       = azurerm_subnet.private.address_prefixes[0]
}

output "public_nsg_name" {
  description = "Network security group associated with the public subnet."
  value       = azurerm_network_security_group.public.name
}

output "private_nsg_name" {
  description = "Network security group associated with the private subnet."
  value       = azurerm_network_security_group.private.name
}

output "data_disk_name" {
  description = "Name of the persistent CloudVault data managed disk."
  value       = azurerm_managed_disk.data.name
}

output "data_disk_lun" {
  description = "LUN of the data disk attached to the VM (/dev/disk/azure/scsi1/lun10)."
  value       = azurerm_virtual_machine_data_disk_attachment.data.lun
}

output "data_disk_size_gb" {
  description = "Size of the data managed disk in GiB."
  value       = azurerm_managed_disk.data.disk_size_gb
}

output "baseline_snapshot_name" {
  description = "Name of the Terraform-managed baseline snapshot."
  value       = azurerm_snapshot.baseline.name
}

output "storage_account_name" {
  description = "Globally unique storage account name."
  value       = azurerm_storage_account.this.name
}

output "storage_container_name" {
  description = "Private blob container name."
  value       = azurerm_storage_container.blobs.name
}

output "blob_endpoint" {
  description = "Blob service endpoint of the storage account."
  value       = azurerm_storage_account.this.primary_blob_endpoint
}

output "deployer_object_id" {
  description = "Object ID of the deploying principal that receives Storage Blob Data Contributor on the storage account."
  value       = local.deployer_object_id
}

output "vm_identity_principal_id" {
  description = "Principal ID of the VM's system-assigned managed identity, which has Storage Blob Data Contributor on the blob container only."
  value       = azurerm_linux_virtual_machine.this.identity[0].principal_id
}
