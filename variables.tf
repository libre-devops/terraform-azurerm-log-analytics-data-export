variable "workspace_id" {
  description = <<-EOT
    Resource id of the Log Analytics workspace. Both the export rules and the table settings hang off
    it, and the export rules' resource group is derived from this id rather than asked for
    separately, because a data export rule is an ARM child of the workspace and cannot live anywhere
    else.
  EOT

  type = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.OperationalInsights/workspaces/[^/]+$", var.workspace_id))
    error_message = "workspace_id must be a full Log Analytics workspace resource id, of the form /subscriptions/<id>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<name>."
  }
}

variable "data_export_rules" {
  description = <<-EOT
    Continuous data export rules, keyed by rule name. Each streams the named tables out of the
    workspace as the data arrives, to a storage account or Event Hubs. This is the supported path
    into an external SIEM (Splunk through the Add-on for Microsoft Cloud Services reads the Event
    Hub), into a tamper-protected archive (a storage account with an immutability policy), or into a
    cheap long-term store.

    enabled defaults to TRUE here, which differs from the AzureRM provider's own default of false. A
    rule you took the trouble to declare is a rule you want running, and a silently disabled export
    that reports success is a bad default for something whose whole job is to move data.

    The platform limits are enforced at plan time where they can be:

      - Ten active rules per workspace, each covering as many tables as you like.
      - A storage account may back only one rule in the workspace.
      - Destinations must be in the same region as the workspace, which no id reveals, so it is on
        you. A cross-region destination fails at apply.
      - Premium storage accounts are not supported.

    Exporting to an Event Hubs NAMESPACE creates one event hub per table, named am-<TableName>.
    Basic and Standard namespaces cap at ten event hubs, so more than ten tables to a namespace
    needs either several namespaces or a single named event hub as the destination instead. A check
    block reports this.
  EOT

  type = map(object({
    destination_resource_id = string
    table_names             = set(string)

    enabled = optional(bool, true)
  }))

  default = {}

  validation {
    condition     = length(var.data_export_rules) <= 10
    error_message = "A workspace supports at most 10 active data export rules; this call declares ${length(var.data_export_rules)}. Combine tables into fewer rules, since a single rule can name many."
  }

  validation {
    condition     = alltrue([for rule in var.data_export_rules : length(rule.table_names) > 0])
    error_message = "Each data export rule needs at least one table name."
  }

  validation {
    condition = alltrue([
      for name in keys(var.data_export_rules) : can(regex("^[A-Za-z0-9][A-Za-z0-9-]{2,61}[A-Za-z0-9]$", name))
    ])
    error_message = "Each data export rule name must be 4 to 63 characters of letters, digits and hyphens, starting and ending with a letter or digit."
  }

  validation {
    condition = alltrue([
      for rule in var.data_export_rules : can(regex(
        "(?i)/providers/Microsoft\\.(Storage/storageAccounts|EventHub/namespaces)/[^/]+(/eventhubs/[^/]+)?$",
        rule.destination_resource_id
      ))
    ])
    error_message = "Each data export rule destination_resource_id must be a storage account, an Event Hubs namespace, or an event hub within a namespace."
  }

  # Documented platform rule, and the failure it prevents is a confusing one: the second rule is
  # rejected at apply with a message about the destination rather than about the collision.
  validation {
    condition = length([
      for rule in var.data_export_rules : lower(rule.destination_resource_id)
      if can(regex("(?i)/providers/Microsoft\\.Storage/storageAccounts/[^/]+$", rule.destination_resource_id))
      ]) == length(distinct([
        for rule in var.data_export_rules : lower(rule.destination_resource_id)
        if can(regex("(?i)/providers/Microsoft\\.Storage/storageAccounts/[^/]+$", rule.destination_resource_id))
    ]))
    error_message = "Two data export rules name the same storage account. A storage account may back only one rule in a workspace; use a separate account, or merge the tables into one rule."
  }

  validation {
    condition = alltrue([
      for rule in var.data_export_rules :
      alltrue([for table in rule.table_names : can(regex("^[A-Za-z][A-Za-z0-9_]{2,62}$", table))])
    ])
    error_message = "Table names must be valid Log Analytics table names: a letter followed by letters, digits or underscores."
  }
}

variable "basic_plan_acknowledged" {
  description = <<-EOT
    Tables you have confirmed no scheduled alert rule reads, and which may therefore sit on the Basic
    plan without warning.

    A Basic table cannot be queried by a scheduled alert rule, so moving a table onto Basic stops any
    Sentinel analytics rule that reads it from ever matching again, with no error and nothing in the
    rule's own run history explaining why. The module warns about every Basic table for that reason.

    Naming a table here silences the warning for it. That is deliberate: the acknowledgement lives in
    code, gets reviewed in the pull request that introduces it, and turns a warning that would
    otherwise fire on every plan forever into a decision somebody made once and signed.
  EOT

  type    = set(string)
  default = []
}

variable "table_plans" {
  description = <<-EOT
    Per table plan and retention, keyed by table name. This is the largest cost lever a workspace
    has, and it is the one nothing else in the library reaches: the workspace module sets plan and
    retention on CUSTOM tables only, so the high volume built-in tables sit on defaults forever.

    This resource does NOT create or delete tables. It changes settings on tables that already
    exist, and removing an entry reverts that table to the workspace default retention rather than
    leaving it as you last set it.

    plan is Analytics or Basic. The AzureRM provider does not yet expose the Auxiliary plan, so a
    table destined for Auxiliary has to be set outside this module for now.

      - Analytics: queryable normally, retention 4 to 730 days.
      - Basic: cheaper ingestion, retention fixed at 30 days and not settable, and the query surface
        is restricted. Critically, a Basic table cannot be used by a scheduled alert rule, so moving
        a table a Sentinel analytics rule reads onto Basic breaks that detection silently. A check
        block reports every table this call puts on Basic for exactly that reason.

    retention_in_days is analytics retention. Below 31 days it saves nothing, because 31 days are
    included in the ingestion price; a check block reports that too.

    total_retention_in_days adds cheap long-term retention on top, reachable only by search job. It
    accepts 4 to 730, or one of the yearly steps up to 4383 (12 years).
  EOT

  type = map(object({
    plan                    = optional(string, "Analytics")
    retention_in_days       = optional(number)
    total_retention_in_days = optional(number)
  }))

  default = {}

  validation {
    condition     = alltrue([for table in var.table_plans : contains(["Analytics", "Basic"], table.plan)])
    error_message = "table_plans plan must be Analytics or Basic. The Auxiliary plan is not yet exposed by the AzureRM provider."
  }

  validation {
    condition = alltrue([
      for name in keys(var.table_plans) : can(regex("^[A-Za-z][A-Za-z0-9_]{2,62}$", name))
    ])
    error_message = "table_plans keys must be valid Log Analytics table names."
  }

  # The API fixes Basic retention at 30 days and rejects an explicit value, so catch it here rather
  # than at apply.
  validation {
    condition = alltrue([
      for table in var.table_plans :
      table.plan == "Basic" ? table.retention_in_days == null : true
    ])
    error_message = "retention_in_days cannot be set on a Basic table: the platform fixes it at 30 days. Remove the value, or move the table to the Analytics plan."
  }

  validation {
    condition = alltrue([
      for table in var.table_plans :
      table.retention_in_days == null ? true : (table.retention_in_days >= 4 && table.retention_in_days <= 730)
    ])
    error_message = "retention_in_days must be between 4 and 730."
  }

  validation {
    condition = alltrue([
      for table in var.table_plans :
      table.total_retention_in_days == null ? true : (
        (table.total_retention_in_days >= 4 && table.total_retention_in_days <= 730) ||
        contains([1095, 1460, 1826, 2191, 2556, 2922, 3288, 3653, 4018, 4383], table.total_retention_in_days)
      )
    ])
    error_message = "total_retention_in_days must be 4 to 730, or one of the yearly steps 1095, 1460, 1826, 2191, 2556, 2922, 3288, 3653, 4018, 4383."
  }

  # Total retention is analytics retention plus the long-term tail, so a total below the analytics
  # period is a contradiction the API will not resolve the way the author expects.
  validation {
    condition = alltrue([
      for table in var.table_plans :
      (table.retention_in_days == null || table.total_retention_in_days == null)
      ? true
      : table.total_retention_in_days >= table.retention_in_days
    ])
    error_message = "total_retention_in_days must be greater than or equal to retention_in_days: total retention includes the analytics period, it does not sit beside it."
  }
}
