resource "azurerm_network_interface" "vm" {
  name                = "nic-vm-${local.name_suffix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.vm.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_windows_virtual_machine" "main" {
  name                  = "vm-${local.name_suffix}"
  computer_name         = "vm-${var.environment}-01" # Windows computer names are limited to 15 characters.
  location              = azurerm_resource_group.main.location
  resource_group_name   = azurerm_resource_group.main.name
  size                  = var.vm_size
  admin_username        = var.admin_username
  admin_password        = var.admin_password
  network_interface_ids = [azurerm_network_interface.vm.id]
  patch_mode            = "AutomaticByPlatform" # Azure installs security updates for you
  patch_assessment_mode = "AutomaticByPlatform"
  secure_boot_enabled   = true # Trusted Launch: only trusted code can boot
  vtpm_enabled          = true # Trusted Launch: a virtual security chip (TPM)
  tags                  = local.tags

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2025-datacenter-azure-edition"
    version   = "latest"
  }

  # Lets you see the VM's screen in the portal if it ever fails to start.
  boot_diagnostics {}
}
