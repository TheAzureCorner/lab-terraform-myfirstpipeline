# Remote state in Azure Storage, authenticated with Microsoft Entra ID (no storage keys).
# Replace storage_account_name with the account you created in docs/setup.md.
terraform {
  backend "azurerm" {
    use_azuread_auth     = true
    storage_account_name = "REPLACE_ME"
    container_name       = "tfstate"
    key                  = "myfirstpipeline.dev.tfstate"
  }
}
