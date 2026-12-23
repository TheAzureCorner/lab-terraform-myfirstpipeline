variable "admin_password" {
  type        = string
  description = "Local administrator password for the VM. Supply via the TF_VAR_admin_password environment variable, never in a file."
  sensitive   = true

  validation {
    condition     = length(var.admin_password) >= 12
    error_message = "The VM password must be at least 12 characters."
  }
}

variable "admin_username" {
  type        = string
  description = "Local administrator username for the VM."
  default     = "azureadmin"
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
