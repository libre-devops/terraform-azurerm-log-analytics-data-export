<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Log Analytics Data Export

Where workspace data goes, and what it costs to keep it: continuous export rules to storage or Event
Hubs, and per table plan and retention.

[![CI](https://github.com/libre-devops/terraform-azurerm-log-analytics-data-export/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-log-analytics-data-export/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-log-analytics-data-export?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-log-analytics-data-export/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-log-analytics-data-export)](./LICENSE)

---

## Overview

Two resources, one question: what leaves the workspace, and how long does the rest stay. Data export
is the supported route into an external SIEM or a tamper-protected archive, and table plans are the
largest cost lever a workspace has. Neither is reached by
[`terraform-azurerm-log-analytics-workspace`](https://github.com/libre-devops/terraform-azurerm-log-analytics-workspace),
which sets plan and retention on CUSTOM tables only, so the high volume built-in tables sit on
defaults forever.

- **One id in, resource group derived.** A data export rule is an ARM child of the workspace, so its
  resource group cannot differ. The module derives it from `workspace_id` rather than asking for a
  name that must agree with an id.
- **`enabled` defaults to TRUE**, against the AzureRM provider's own default of `false`. A rule you
  took the trouble to declare is a rule you want running, and a silently disabled export that
  reports success is a bad default for something whose whole job is to move data.
- **Platform limits are enforced at plan time.** Ten rules per workspace. A storage account may back
  only one rule. Rule names 4 to 63 characters. Valid destination kinds. Basic tables reject an
  explicit retention because the platform fixes it at 30 days. Total retention must be a permitted
  step and must not fall below analytics retention.
- **`event_hub_names` tells the consumer what to subscribe to.** Exporting to a NAMESPACE
  auto-creates one hub per table, named `am-<TableName>`. That name is what a Splunk add-on needs,
  and it is otherwise discovered by looking in the portal after the fact.

### The check that matters most

A table on the **Basic** plan cannot be read by a scheduled alert rule. Move a table that a Sentinel
analytics rule queries onto Basic and that detection stops matching: no error, no failed run, and
nothing in the rule's own history explaining why it went quiet. The module warns about every Basic
table for that reason.

Because a legitimate Basic table would then warn on every plan forever, the warning is silenced by
naming the table in `basic_plan_acknowledged`. That is deliberate: the acknowledgement lives in code,
gets reviewed in the pull request that introduces it, and turns a permanent warning into a decision
somebody made once and signed. The same pattern as the Trivy waivers below.

Two further advisory checks: more than ten tables exported to an Event Hubs namespace (Basic and
Standard cap at ten hubs, so the excess never starts), and analytics retention below 31 days (which
saves nothing, because 31 days are included in the ingestion price, and only shortens the window an
analyst can query).

### Known limits

- **Region is not checkable.** Destinations must be in the same region as the workspace, and no
  resource id reveals a region, so a mismatch fails at apply rather than at plan.
- **Premium storage accounts are not supported** by data export, and the tier is likewise invisible
  in an id.
- **The Auxiliary plan is not exposed** by the AzureRM provider, so a table destined for Auxiliary
  has to be set outside this module for now.

## Usage

```hcl
module "data_export" {
  source  = "libre-devops/log-analytics-data-export/azurerm"
  version = "~> 5.0"

  workspace_id = module.law.workspace_ids["log-ldo-uks-prd-001"]

  data_export_rules = {
    "siem-forward" = {
      destination_resource_id = azurerm_eventhub.siem.id
      table_names             = ["SecurityEvent", "SigninLogs", "AzureActivity"]
    }
  }

  table_plans = {
    SecurityEvent = {
      retention_in_days       = 180
      total_retention_in_days = 2556
    }
  }
}
```

## Examples

- [`examples/minimal`](./examples/minimal) - one table's retention extended, no destinations needed.
- [`examples/complete`](./examples/complete) - both destination kinds and both table plans, with the
  storage account and Event Hubs namespace they need, applying and destroying in one run.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `export_is_running` | `azurerm_log_analytics_data_export_rule` | Set enabled to true, so that the tables really leave the workspace. The provider creates the rule switched off when enabled is left out. Ignore this while an export is paused on purpose. |
| `table_on_analytics_plan` | `azurerm_log_analytics_workspace_table` | Set plan to Analytics, so that Microsoft Sentinel analytics rules can read the table. Ignore this once you have checked that no rule reads it (`basic_plan_acknowledged` in the Libre DevOps module). |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just plan`, `just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform
policies and their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror
the action, including the storage firewall dance; `just e2e` applies an example then always
destroys it, defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

The test suite is plan-time and offline: `terraform init -backend=false && terraform test` needs no
credentials. Note that `terraform test` treats a `check` block failure as a run failure, so the
advisory checks cannot be asserted from a passing run; they are exercised by hand against a
deliberately broken configuration when they change.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_log_analytics_data_export_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/log_analytics_data_export_rule) | resource |
| [azurerm_log_analytics_workspace_table.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/log_analytics_workspace_table) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_basic_plan_acknowledged"></a> [basic\_plan\_acknowledged](#input\_basic\_plan\_acknowledged) | Tables you have confirmed no scheduled alert rule reads, and which may therefore sit on the Basic<br/>plan without warning.<br/><br/>A Basic table cannot be queried by a scheduled alert rule, so moving a table onto Basic stops any<br/>Sentinel analytics rule that reads it from ever matching again, with no error and nothing in the<br/>rule's own run history explaining why. The module warns about every Basic table for that reason.<br/><br/>Naming a table here silences the warning for it. That is deliberate: the acknowledgement lives in<br/>code, gets reviewed in the pull request that introduces it, and turns a warning that would<br/>otherwise fire on every plan forever into a decision somebody made once and signed. | `set(string)` | `[]` | no |
| <a name="input_data_export_rules"></a> [data\_export\_rules](#input\_data\_export\_rules) | Continuous data export rules, keyed by rule name. Each streams the named tables out of the<br/>workspace as the data arrives, to a storage account or Event Hubs. This is the supported path<br/>into an external SIEM (Splunk through the Add-on for Microsoft Cloud Services reads the Event<br/>Hub), into a tamper-protected archive (a storage account with an immutability policy), or into a<br/>cheap long-term store.<br/><br/>enabled defaults to TRUE here, which differs from the AzureRM provider's own default of false. A<br/>rule you took the trouble to declare is a rule you want running, and a silently disabled export<br/>that reports success is a bad default for something whose whole job is to move data.<br/><br/>The platform limits are enforced at plan time where they can be:<br/><br/>  - Ten active rules per workspace, each covering as many tables as you like.<br/>  - A storage account may back only one rule in the workspace.<br/>  - Destinations must be in the same region as the workspace, which no id reveals, so it is on<br/>    you. A cross-region destination fails at apply.<br/>  - Premium storage accounts are not supported.<br/><br/>Exporting to an Event Hubs NAMESPACE creates one event hub per table, named am-<TableName>.<br/>Basic and Standard namespaces cap at ten event hubs, so more than ten tables to a namespace<br/>needs either several namespaces or a single named event hub as the destination instead. A check<br/>block reports this. | <pre>map(object({<br/>    destination_resource_id = string<br/>    table_names             = set(string)<br/><br/>    enabled = optional(bool, true)<br/>  }))</pre> | `{}` | no |
| <a name="input_table_plans"></a> [table\_plans](#input\_table\_plans) | Per table plan and retention, keyed by table name. This is the largest cost lever a workspace<br/>has, and it is the one nothing else in the library reaches: the workspace module sets plan and<br/>retention on CUSTOM tables only, so the high volume built-in tables sit on defaults forever.<br/><br/>This resource does NOT create or delete tables. It changes settings on tables that already<br/>exist, and removing an entry reverts that table to the workspace default retention rather than<br/>leaving it as you last set it.<br/><br/>plan is Analytics or Basic. The AzureRM provider does not yet expose the Auxiliary plan, so a<br/>table destined for Auxiliary has to be set outside this module for now.<br/><br/>  - Analytics: queryable normally, retention 4 to 730 days.<br/>  - Basic: cheaper ingestion, retention fixed at 30 days and not settable, and the query surface<br/>    is restricted. Critically, a Basic table cannot be used by a scheduled alert rule, so moving<br/>    a table a Sentinel analytics rule reads onto Basic breaks that detection silently. A check<br/>    block reports every table this call puts on Basic for exactly that reason.<br/><br/>retention\_in\_days is analytics retention. Below 31 days it saves nothing, because 31 days are<br/>included in the ingestion price; a check block reports that too.<br/><br/>total\_retention\_in\_days adds cheap long-term retention on top, reachable only by search job. It<br/>accepts 4 to 730, or one of the yearly steps up to 4383 (12 years). | <pre>map(object({<br/>    plan                    = optional(string, "Analytics")<br/>    retention_in_days       = optional(number)<br/>    total_retention_in_days = optional(number)<br/>  }))</pre> | `{}` | no |
| <a name="input_workspace_id"></a> [workspace\_id](#input\_workspace\_id) | Resource id of the Log Analytics workspace. Both the export rules and the table settings hang off<br/>it, and the export rules' resource group is derived from this id rather than asked for<br/>separately, because a data export rule is an ARM child of the workspace and cannot live anywhere<br/>else. | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_basic_plan_tables"></a> [basic\_plan\_tables](#output\_basic\_plan\_tables) | Tables this module puts on the Basic plan, sorted. Worth asserting against in a downstream check, because a Basic table cannot be read by a scheduled alert rule. |
| <a name="output_data_export_rule_export_ids"></a> [data\_export\_rule\_export\_ids](#output\_data\_export\_rule\_export\_ids) | Map of rule name to the export\_rule\_id Azure allocates, which is the identifier that appears in the destination's own diagnostics rather than the ARM id. |
| <a name="output_data_export_rule_ids"></a> [data\_export\_rule\_ids](#output\_data\_export\_rule\_ids) | Map of rule name to its resource id. |
| <a name="output_data_export_rules"></a> [data\_export\_rules](#output\_data\_export\_rules) | The full data export rule objects, keyed by rule name. |
| <a name="output_event_hub_names"></a> [event\_hub\_names](#output\_event\_hub\_names) | The event hub Azure auto-creates for each table exported to an Event Hubs namespace, keyed by rule name. Azure names them am-<TableName>, and a consumer such as a Splunk add-on needs these exact names to subscribe. |
| <a name="output_exported_tables"></a> [exported\_tables](#output\_exported\_tables) | Every table covered by an enabled export rule, deduplicated and sorted. The answer to 'is this table leaving the workspace', which is otherwise a read of every rule. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | The resource group derived from workspace\_id, which is where the export rules are created. |
| <a name="output_table_plan_ids"></a> [table\_plan\_ids](#output\_table\_plan\_ids) | Map of table name to its resource id. |
| <a name="output_table_plans"></a> [table\_plans](#output\_table\_plans) | The full table setting objects, keyed by table name. |
<!-- END_TF_DOCS -->
