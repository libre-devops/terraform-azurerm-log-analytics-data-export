# Complete call: both export destinations and a table plan of each kind, with the storage account
# and Event Hubs namespace they need, so the whole thing applies and destroys in one run.
#
# COST: the Event Hubs namespace is Standard, because Basic has no Auto-inflate and Microsoft
# advises against it for data export. Standard bills per throughput unit whether or not anything
# flows, so this example is cheap but not free, and should not be left running. `just e2e` destroys
# it either way.
#
# REGION: data export destinations must be in the SAME region as the workspace. Nothing in a
# resource id reveals a region, so the module cannot check it and a mismatch fails at apply. Both
# destinations here are built in the workspace's region for that reason.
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

# The archive destination. Microsoft advises a storage account that carries no other, non-monitoring
# data, so export throughput is not competing with anything else.
resource "azurerm_storage_account" "archive" {
  resource_group_name = module.rg.names[local.rg_name]
  location            = local.location
  tags                = module.tags.tags

  name                            = replace("sa${var.short}${var.loc}${terraform.workspace}exp01", "-", "")
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false

  network_rules {
    default_action = "Deny"

    # Data export cannot reach a firewalled destination without the trusted services bypass, so this
    # is load bearing rather than boilerplate.
    bypass = ["AzureServices", "Logging", "Metrics"]
  }
}

# The streaming destination. A single named event hub, not the namespace, so all tables land in one
# hub and the ten-hubs-per-namespace limit on Standard never applies.
resource "azurerm_eventhub_namespace" "siem" {
  resource_group_name = module.rg.names[local.rg_name]
  location            = local.location
  tags                = module.tags.tags

  name                 = "evhns-${var.short}-${var.loc}-${terraform.workspace}-exp01"
  sku                  = "Standard"
  capacity             = 1
  auto_inflate_enabled = false
}

resource "azurerm_eventhub" "siem" {
  name              = "evh-siem-forward"
  namespace_id      = azurerm_eventhub_namespace.siem.id
  partition_count   = 2
  message_retention = 1
}

module "data_export" {
  source = "../../"

  workspace_id = module.law.workspace_ids[local.law_name]

  data_export_rules = {
    # Streaming to a named event hub: the shape an external SIEM consumes. A Splunk Add-on for
    # Microsoft Cloud Services subscribes to this hub directly.
    "siem-forward" = {
      destination_resource_id = azurerm_eventhub.siem.id
      table_names             = ["Heartbeat", "AzureActivity"]
    }

    # Archiving to storage: the shape a tamper-protected retention store consumes. Add an
    # immutability policy to the account to make it genuinely tamper protected.
    "long-term-archive" = {
      destination_resource_id = azurerm_storage_account.archive.id
      table_names             = ["Heartbeat"]
    }
  }

  table_plans = {
    # Analytics with a long tail: 180 days queryable, seven years total. The years beyond 180 days
    # sit in cheap long-term retention, reachable by a search job rather than a normal query.
    Heartbeat = {
      retention_in_days       = 180
      total_retention_in_days = 2556
    }

    # Basic: cheaper ingestion, retention fixed at 30 days by the platform, and NOT readable by a
    # scheduled alert rule. Acknowledged below so the check block stays quiet.
    ContainerLogV2 = {
      plan = "Basic"
    }
  }

  # The signed-off list. Naming a table here records that somebody confirmed no analytics rule reads
  # it before it moved to Basic, and that decision gets reviewed with this file.
  basic_plan_acknowledged = ["ContainerLogV2"]
}
