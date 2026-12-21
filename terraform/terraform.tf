terraform {
  required_version = "~> 1.17"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }
}

# Credentials and subscription come from ARM_* environment variables (OIDC in CI, Azure CLI locally).
provider "azurerm" {
  features {}
}
