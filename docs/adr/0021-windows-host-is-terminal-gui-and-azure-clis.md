# 0021. The Windows host is for the terminal, GUI apps and the Azure CLIs; toolchains live in WSL

- **Date:** 2026-12-20
- **Status:** Accepted. Not implemented yet; tracked as A5 in the
  [2026-11-08 review plan](../plans/2026-11-08-stack-review.md).

## Context

`setup-windows.ps1` installs Node (fnm, `Ensure-Node`, with a shared npm prefix and
`ncu`), the Aspire CLI and Azure Functions Core Tools. It installs no .NET SDK. That
makes the host neither a full development environment nor just a front end to WSL.
Each toolchain on the host costs a second install, update and audit path, as well as
the nvm-windows migration and the PATH handling that comes with it. Code lives and
builds in WSL (`~/code`, Rancher Desktop, the generated shell config).

## Decision

- **What the host keeps:**
  - The terminal and the shell setup: Windows Terminal
    ([ADR 0023](0023-windows-terminal-default-wezterm-optional.md)), pwsh 7 and
    Starship.
  - GUI apps: VS Code, Rancher Desktop, PowerToys, 1Password, the T3 Code desktop app.
  - The Azure and Kubernetes CLIs used against clients from either side: az, azd,
    kubelogin, k9s, kubectx/kubens and stern. kubectl and helm come with Rancher
    Desktop.
  - The agent CLIs that ship native builds: Claude Code, Codex and OpenCode.
  - The CLI tools that give pwsh the same feel as the WSL shell (`CliTools`).
- **What stops being installed on new machines:** Node (fnm, the npm prefix, `ncu`),
  the Aspire CLI and Azure Functions Core Tools. They are installed in WSL instead, where
  `setup-ubuntu.sh` already has Node and aspire.
- **Existing installs are left alone.** Setup does not uninstall them. `audit-windows.ps1`
  reports them as extras, with an uninstall hint.
- The Dev Drive and the NuGet/npm cache relocation stay. They cost nothing, and help
  anyone who builds on the host with Visual Studio.

## Alternatives considered

- **Make the host a full dev environment (add the .NET SDK):** doubles every toolchain
  and its pins, for builds that run in WSL anyway.
- **Keep the current mix and document it:** keeps paying for toolchains nobody is
  expected to build with.
- **Uninstall the host toolchains actively (ask/yes/no, like the nvm migration):** more
  code for a one-time cleanup. The audit hint does the same job, at the user's pace.

## Consequences

- `Ensure-Node`, `MigrateLegacyNode`, `Update-Node`, and the audit's Node (fnm) section
  can be removed or reduced to "report as extra". This is the largest single cut in the
  Windows scripts.
- Someone who builds on the host has to install their own toolchain. docs/windows.md
  says so.
- Aspire and Functions projects run from WSL. Their tooling has supported that for a
  long time, but `func start` and the Aspire dashboard are now opened from WSL.
- Under [ADR 0020](0020-tools-via-mise-on-both-platforms.md), mise on Windows manages
  only the CLI tools listed above, not Node.
