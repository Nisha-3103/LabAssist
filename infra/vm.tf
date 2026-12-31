resource "azurerm_linux_virtual_machine" "labassist_vm" {
  name                = "labassist-vm"
  computer_name       = "labassist"
  resource_group_name = data.azurerm_resource_group.labassist.name
  location            = data.azurerm_resource_group.labassist.location
  size                = var.vm_size
  identity {
    type = "UserAssigned"
    identity_ids = [
      data.azurerm_user_assigned_identity.labassist_vm.id
    ]
  }
  admin_username                  = var.admin_username
  disable_password_authentication = true

  network_interface_ids = [
    azurerm_network_interface.labassist_nic.id
  ]

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    name                 = "labassist-os-disk"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  tags = {
    Project     = var.project_name
    Environment = var.environment
  }
}
