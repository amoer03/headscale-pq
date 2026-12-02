# headscale-pq

A small Nix flake pairing pinned, unmodified upstream Headscale and Tailscale
builds, with NixOS integration tests for hybrid WireGuard handshakes.

**Experimental development snapshots.** This is not a custom cryptographic
implementation, an upstream release, or a claim that every connection in a
mixed-version tailnet is post-quantum protected.

## Why a wrapper?

[Headscale](https://github.com/juanfont/headscale/blob/main/flake.nix) and
[Tailscale](https://github.com/tailscale/tailscale/blob/main/flake.nix) already
publish flakes. This repository reuses their packages and Headscale's public
[NixOS test kit](https://github.com/juanfont/headscale/blob/main/nix/README.md),
pins them together, and tests actual completed hybrid handshakes. No crypto
patches are applied.

The Headscale pin includes the
[per-peer capability fix](https://github.com/juanfont/headscale/commit/5cdc76246e6c771115eafe929cbbe7f277cbe84d).
The Tailscale pin selects hybrid handshakes for peers advertising capability
152 or later, unless their disable-hybrid-handshakes capability is set.
Headscale coordinates peers; the clients perform encryption.

## Build

```sh
nix build github:amoer03/headscale-pq#headscale
nix build github:amoer03/headscale-pq#tailscale
```

Package outputs target `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`.
CI integration tests target `x86_64-linux` with KVM. Other platforms are not
covered by those integration tests. Initial builds may compile the upstream
Go toolchain and take substantial time.

## NixOS

Add an input and commit your resulting `flake.lock`:

```nix
inputs.headscale-pq.url = "github:amoer03/headscale-pq";
```

On the Headscale server:

```nix
imports = [ inputs.headscale-pq.nixosModules.headscale ];
services.headscale = {
  enable = true;
  settings.server_url = "https://headscale.example.com";
};
```

Configure your normal HTTPS reverse proxy and Headscale policy separately.
On **each** participating NixOS client:

```nix
imports = [ inputs.headscale-pq.nixosModules.tailscale ];
services.tailscale.enable = true;
```

Then enroll normally:

```sh
sudo tailscale up --login-server=https://headscale.example.com
```

The combined `nixosModules.default` imports both modules; neither module
enables a service automatically. Keep auth keys and other secrets outside
Nix source and the Nix store. This flake does not change an existing running
deployment until you explicitly rebuild and switch it.

## Tests and verification

```sh
nix flake check -L
# Run either VM scenario individually on an x86_64 Linux host with KVM:
nix build -L .#checks.x86_64-linux.hybrid-direct
nix build -L .#checks.x86_64-linux.hybrid-derp
```

Each scenario starts a real Headscale server and two pinned Tailscale clients,
enrolls them, checks the expected direct/DERP path, sends IP traffic both ways,
and requires completed hybrid handshakes on both clients with no completed
classical handshakes. It also checks connectivity after restarting Headscale.
The test kit's plaintext control URL and self-signed DERP certificate are
restricted to isolated test VMs, not used by the deployment modules.

For a running client, inspect:

```sh
sudo tailscale debug metrics | grep wireguard_handshake
```

Positive `wireguard_handshake_hybrid_initiator_completed` or
`wireguard_handshake_hybrid_responder_completed` values show that this daemon
has completed hybrid handshakes. These are aggregate counters, not a per-peer
security guarantee. A successful ping alone does not establish PQ protection.

Both peers must support hybrid handshakes. Older peers remain classical;
this flake does not enforce a PQ-only policy or protect against a malicious
control server altering advertised capabilities. It does not claim PQ
authentication, control-plane PQ security, or an independent cryptographic
audit. Use the CI result for the exact commit, not the repository name, as
evidence that the tested pairing passed.

## Updating

Change the explicit upstream revisions in `flake.nix`, regenerate the lock
with `nix flake lock`, and run both integration scenarios before deploying.
Keep the upstream vendor hashes and Go toolchain requirements intact. The
Tailscale upstream flake warns that its vendor hash can lag source changes;
a new revision is not considered compatible until its build and tests pass.

## License

Wrapper and tests: MIT. Headscale, Tailscale, and their dependencies retain
their respective upstream licenses.
