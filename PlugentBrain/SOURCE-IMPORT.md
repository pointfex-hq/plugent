# PlugentBrain source baseline

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<../plan/Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

Build from the checked-in PlugentBrain directory. The local clean Gate 1 run passed after removal of known Hub runtime paths, rebranding and addition of a fixed loopback relay. Use the [local guide](../plan/gate-1/README.md) to reproduce the exact review commit. Upstream provenance below is historical.

This directory is a Community Edition source snapshot of the local `PlugentBrain` folder. Before import, all 10,225 files and symlinks in that folder matched Chatwoot upstream commit `c9204f1e8481c1b4268f26751048e1e8c897b675` byte for byte. There were no additional local files. This import preserves that public core and its notices. It omits the top-level `enterprise/` directory and `spec/enterprise/`, following Chatwoot's CE build exclusions.

- [Upstream source commit](https://github.com/chatwoot/chatwoot/commit/c9204f1e8481c1b4268f26751048e1e8c897b675)
- [License and third-party notice terms](LICENSE)
- [Upstream CE build workflow](https://github.com/chatwoot/chatwoot/blob/c9204f1e8481c1b4268f26751048e1e8c897b675/.github/workflows/publish_foss_docker.yml)

For native development, start in this directory and follow the pinned Ruby, Node and pnpm versions and the [upstream setup guide](https://developers.chatwoot.com/contributing-guide/setup-guide). The [Gate 1 runbook](../plan/gate-1/README.md) still uses the separate Chatwoot `v4.20.3` release commit `bd8fd880b44165deb1e44b1e832764747929e88b` for replica verification. Evidence for that release does not verify a build of this development snapshot.
