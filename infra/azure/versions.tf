terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.6, < 4.0"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.11, < 1.0"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      # Extra guard against deleting a resource group that still contains resources.
      prevent_deletion_if_contains_resources = true
    }
  }

  # Leave null to use the subscription selected by `az login` or ARM_SUBSCRIPTION_ID.
  subscription_id = var.subscription_id

  # Required because the storage account disables Shared Key access and the
  # private blob container is managed through Microsoft Entra ID / RBAC.
  storage_use_azuread = true
}
