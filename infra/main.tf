data "azurerm_resource_group" "labassist" {
  name = var.resource_group_name
}
data "azurerm_user_assigned_identity" "labassist_vm" {
  name                = "labassist-vm-identity"
  resource_group_name = var.resource_group_name
}
