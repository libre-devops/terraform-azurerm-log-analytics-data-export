<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Both export destination kinds and both table plans, with the storage account and Event Hubs
namespace they need, so the whole thing applies and destroys in one run.

**Cost:** the Event Hubs namespace is Standard, because Basic has no Auto-inflate and Microsoft
advises against it for data export. Standard bills per throughput unit whether or not anything
flows, so this example is cheap but not free and should not be left running.

**Region:** data export destinations must be in the **same region** as the workspace. Nothing in a
resource id reveals a region, so the module cannot check it and a mismatch fails at apply. Both
destinations here are built in the workspace's region for that reason.

Two details worth copying: the storage account's `network_rules` bypass is load bearing, because
data export cannot reach a firewalled destination without the trusted services bypass; and the export
targets a **named event hub** rather than the namespace, so all tables land in one hub and the
ten-hubs-per-namespace limit never applies.

Run it with `just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
