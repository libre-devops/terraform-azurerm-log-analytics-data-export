# Minimal call: one table's retention extended, and nothing exported.
#
# Both inputs are optional, so the smallest valid call is either one. Table retention is chosen here
# because it needs no destination resource and costs nothing on an empty workspace, where an export
# rule would need a storage account or Event Hubs namespace standing alongside it.
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  law_name = "log-${var.short}-${var.loc}-${terraform.workspace}-001"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "craig@craigthacker.dev"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 4.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "law" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 4.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  log_analytics_workspaces = {
    (local.law_name) = {}
  }
}

module "data_export" {
  source = "../../"

  workspace_id = module.law.workspace_ids[local.law_name]

  # Heartbeat is tiny and present in every workspace, so it is a safe table to demonstrate on. The
  # 90 day analytics retention is above the 31 days included in the ingestion price, so this is a
  # real (if small) change rather than a no-op.
  table_plans = {
    Heartbeat = {
      retention_in_days = 90
    }
  }
}
