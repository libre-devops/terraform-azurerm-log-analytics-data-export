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
