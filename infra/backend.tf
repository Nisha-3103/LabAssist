terraform {
  backend "azurerm" {
    resource_group_name  = "RG-Birlasoft20"
    storage_account_name = "labassiststate44d80e79"
    container_name       = "tfstate"
    key                  = "labassist.tfstate"
    use_azuread_auth     = true
  }
}
