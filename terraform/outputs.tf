output "admin_username" {
  type        = string
  description = "Username to sign in to the VM through Bastion."
  value       = azurerm_windows_virtual_machine.main.admin_username
}

output "resource_group_name" {
  type        = string
  description = "Name of the resource group that contains every lab resource."
  value       = azurerm_resource_group.main.name
}

output "resource_group_portal_url" {
  type        = string
  description = "Direct Azure portal link to the resource group."
  value       = "https://portal.azure.com/#resource${azurerm_resource_group.main.id}"
}

output "vm_private_ip" {
  type        = string
  description = "Private IP address of the VM. It has no public IP."
  value       = azurerm_network_interface.vm.private_ip_address
}
