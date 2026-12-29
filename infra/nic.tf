resource "azurerm_network_interface" "labassist_nic" {
  name                = "labassist-nic"
  location            = data.azurerm_resource_group.labassist.location
  resource_group_name = data.azurerm_resource_group.labassist.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.labassist_subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.labassist_public_ip.id
  }

  tags = {
    Project     = var.project_name
    Environment = var.environment
  }
}
resource "azurerm_network_interface_security_group_association" "labassist_nic_nsg" {
  network_interface_id      = azurerm_network_interface.labassist_nic.id
  network_security_group_id = azurerm_network_security_group.labassist_nsg.id
}
