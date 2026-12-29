resource "azurerm_virtual_network" "labassist_vnet" {
  name                = "labassist-vnet"
  location            = data.azurerm_resource_group.labassist.location
  resource_group_name = data.azurerm_resource_group.labassist.name
  address_space       = ["10.20.0.0/16"]

  tags = {
    Project     = var.project_name
    Environment = var.environment
  }
}

resource "azurerm_subnet" "labassist_subnet" {
  name                 = "labassist-subnet"
  resource_group_name  = data.azurerm_resource_group.labassist.name
  virtual_network_name = azurerm_virtual_network.labassist_vnet.name
  address_prefixes     = ["10.20.1.0/24"]
}
resource "azurerm_public_ip" "labassist_public_ip" {
  name                = "labassist-public-ip"
  location            = data.azurerm_resource_group.labassist.location
  resource_group_name = data.azurerm_resource_group.labassist.name
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = {
    Project     = var.project_name
    Environment = var.environment
  }
}
