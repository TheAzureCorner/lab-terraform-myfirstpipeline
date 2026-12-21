variable "admin_password" {
  type        = string
  description = "Local administrator password for the VM. Supply via the TF_VAR_admin_password environment variable, never in a file."
  sensitive   = true

  validation {
    condition = (
      length(var.admin_password) >= 12 &&
      length(var.admin_password) <= 123 &&
      (
        (can(regex("[a-z]", var.admin_password)) ? 1 : 0) +
        (can(regex("[A-Z]", var.admin_password)) ? 1 : 0) +
        (can(regex("[0-9]", var.admin_password)) ? 1 : 0) +
        (can(regex("[^a-zA-Z0-9]", var.admin_password)) ? 1 : 0)
      ) >= 3
    )
    error_message = "The password must be 12-123 characters and contain at least three of: lowercase, uppercase, number, special character."
  }
}

variable "admin_username" {
  type        = string
  description = "Local administrator username for the VM."
  default     = "azureadmin"

  validation {
    condition     = !contains(["admin", "administrator", "guest", "root", "user"], lower(var.admin_username))
    error_message = "Azure does not allow common usernames such as admin, administrator, guest, root or user."
  }
}

variable "environment" {
  type        = string
  description = "Short environment name, used in resource names and tags."
  default     = "dev"

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "The environment must be one of: dev, test, prod."
  }
}

variable "location" {
  type        = string
  description = "Azure region for all resources."
  default     = "uksouth"
}

variable "vm_size" {
  type        = string
  description = "Azure VM size. Must support Trusted Launch (Gen2)."
  default     = "Standard_B2as_v2"
}

variable "workload" {
  type        = string
  description = "Short workload name, used in resource names and tags."
  default     = "myfirstpipeline"

  validation {
    condition     = can(regex("^[a-z0-9]{2,15}$", var.workload))
    error_message = "The workload name must be 2-15 lowercase letters or numbers."
  }
}
