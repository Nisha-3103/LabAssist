variable "subscription_id" {
  description = "Azure subscription ID"
  type        = string
}

variable "resource_group_name" {
  description = "Existing assigned resource group"
  type        = string
}

variable "location" {
  description = "Azure deployment region"
  type        = string
}

variable "project_name" {
  description = "Project name"
  type        = string
  default     = "labassist"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}
variable "admin_source_cidr" {
  description = "Approved public IP address allowed to access SSH"
  type        = string
}
variable "vm_size" {
  description = "Azure virtual machine size approved for the lab"
  type        = string
  default     = "Standard_B2ls_v2"
}

variable "admin_username" {
  description = "Linux VM administrator username"
  type        = string
  default     = "labadmin"
}

variable "ssh_public_key" {
  description = "SSH public key for VM access"
  type        = string
  sensitive   = true
}
