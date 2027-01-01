# Runtime

Intentionally public runtime deliverables.

Current contents:

- `manifest.json`, the public runtime artifact reference and policy record
- `slate`, the public command-line runtime

`manifest.json` describes version, platform, architecture, checksum, CLI
contract version, report schema version, and whether the binary is available.

Runtime deliverables expose the documented CLI and report contracts.
They do not expose private validation engine internals or validation engine
implementation source.

See the [CLI contract](../docs/cli-contract.md#inputs) for how to supply a
package, observed movie state, or both. The report heading identifies the
checks that ran.

For the runtime helpers bundled into Slate.app when you build it, see the
[runtime package guide](../docs/runtime-package.md).
