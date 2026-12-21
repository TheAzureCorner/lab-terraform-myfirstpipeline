locals {
  name_suffix = "${var.workload}-${var.environment}"

  vnet_address_space    = "10.0.0.0/16"
  vm_subnet_prefix      = "10.0.1.0/24"
  bastion_subnet_prefix = "10.0.2.0/26"

  tags = {
    environment = var.environment
    managed_by  = "terraform"
    workload    = var.workload
  }
}
