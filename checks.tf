locals {
  # Basic and Standard Event Hubs namespaces cap at ten event hubs, and a namespace destination
  # auto-creates one hub per exported table.
  event_hub_namespace_limit = 10

  namespace_rules_over_limit = {
    for name, rule in local.namespace_destination_rules : name => length(rule.table_names)
    if length(rule.table_names) > local.event_hub_namespace_limit
  }

  # Thirty-one days of analytics retention are included in the ingestion price, so anything shorter
  # costs the same and only loses data.
  # The nested conditional is load bearing: Terraform does not short-circuit &&, so a null guard
  # written as `x != null && x < 31` still evaluates the comparison and fails with "argument must
  # not be null" on the tables that have no retention set.
  tables_under_the_free_retention = {
    for name, table in var.table_plans : name => table.retention_in_days
    if table.retention_in_days == null ? false : table.retention_in_days < 31
  }

  basic_plan_tables = sort([for name, table in var.table_plans : name if table.plan == "Basic"])

  # Basic tables the caller has not signed off. The acknowledgement is what stops a legitimate,
  # reviewed Basic table warning on every plan for the rest of its life.
  basic_plan_unacknowledged = sort(tolist(setsubtract(
    toset(local.basic_plan_tables),
    var.basic_plan_acknowledged,
  )))
}

# check blocks run after plan and apply and warn without blocking. Each of these describes a
# configuration that applies cleanly and then costs money, loses data, or silently stops a detection.

# The single most damaging thing this module can do. A Basic table cannot be read by a scheduled
# alert rule, so moving a table that a Sentinel analytics rule queries onto Basic disables that
# detection without touching the rule, without an error, and without anything in the rule's own
# history saying why it stopped matching.
check "basic_plan_breaks_scheduled_rules" {
  assert {
    condition     = length(local.basic_plan_unacknowledged) == 0
    error_message = "These tables are on the Basic plan, which cannot be queried by a scheduled alert rule: ${join(", ", local.basic_plan_unacknowledged)}. Moving a table to Basic stops any Sentinel analytics rule that reads it from matching, with no error and nothing in the rule's history saying why. Confirm no rule reads them, then add them to basic_plan_acknowledged to record that decision and silence this (advisory)."
  }
}

# A namespace destination fans out into one auto-created event hub per table, named am-<TableName>.
# Past ten, a Basic or Standard namespace simply refuses to create more, and the export for those
# tables never starts.
check "event_hub_namespace_within_hub_limit" {
  assert {
    condition     = length(local.namespace_rules_over_limit) == 0
    error_message = "These rules export more than ${local.event_hub_namespace_limit} tables to an Event Hubs NAMESPACE, which auto-creates one hub per table and exceeds the Basic and Standard tier limit: ${join(", ", [for name, count in local.namespace_rules_over_limit : "${name} (${count} tables)"])}. Split across namespaces, name a single event hub as the destination instead, or use a Premium or Dedicated namespace (advisory)."
  }
}

# Shortening analytics retention below 31 days is a common false economy: the price of ingestion
# already includes 31 days, so the change saves nothing and only shortens the window an analyst has
# to investigate in.
check "retention_below_the_included_period" {
  assert {
    condition     = length(local.tables_under_the_free_retention) == 0
    error_message = "These tables set analytics retention below 31 days, which saves nothing because 31 days are included in the ingestion price, and shortens the window an analyst can query: ${join(", ", [for name, days in local.tables_under_the_free_retention : "${name} (${days}d)"])} (advisory)."
  }
}

# Note: there is deliberately NO check for a disabled export rule. The trap it would guard against
# is the AzureRM provider defaulting enabled to false, and this module already defaults it to true.
# With that fixed, the only way to reach a disabled rule is to ask for one, and warning about a
# deliberate choice is noise. The exported_tables output excludes disabled rules instead, so the
# question "is this table leaving the workspace" still has an honest answer.
