{
  self,
  headscale,
  relay,
}:
{ lib, pkgs, ... }:
let
  peer = {
    imports = [
      headscale.nixosModules.testkit-peer
      self.nixosModules.tailscale
    ];
    systemd.services.tailscaled.environment = lib.optionalAttrs relay {
      TS_DEBUG_ALWAYS_USE_DERP = "1";
    };
  };
in
{
  name = "headscale-hybrid-${if relay then "derp" else "direct"}";
  nodes = {
    headscale.imports = [ headscale.nixosModules.testkit ];
    alice = peer;
    bob = peer;
  };
  testScript = ''
    import json

    def metrics(node):
        values = {}
        for line in node.succeed("tailscale debug metrics").splitlines():
            if line and not line.startswith("#"):
                name, value = line.split()[:2]
                values[name] = float(value)
        return values

    def assert_hybrid(node):
        values = metrics(node)
        completed = sum(values.get("wireguard_handshake_hybrid_" + role + "_completed", 0)
                        for role in ["initiator", "responder"])
        assert completed > 0, f"{node.name}: no completed hybrid handshake: {values}"
        classical = sum(values.get("wireguard_handshake_" + role + "_completed", 0)
                        for role in ["initiator", "responder"])
        assert classical == 0, f"{node.name}: unexpected classical handshake: {values}"

    start_all()
    key = headscale.succeed("hs-authkey test").strip()
    for node in [alice, bob]:
        node.succeed(f"hs-join {key}")

    ${
      if relay then
        ''
          alice.wait_until_succeeds("tailscale ping --until-direct=false -c 1 bob | grep -F 'via DERP(headscale)'")
        ''
      else
        ''
          alice.wait_until_succeeds("tailscale ping --until-direct=true -c 5 bob | grep -E 'via [0-9]+[.]'")
        ''
    }

    alice_ip = alice.succeed("tailscale ip -4").strip()
    bob_ip = bob.succeed("tailscale ip -4").strip()
    alice.wait_until_succeeds(f"ping -c 3 {bob_ip}")
    bob.wait_until_succeeds(f"ping -c 3 {alice_ip}")
    assert_hybrid(alice)
    assert_hybrid(bob)

    # Reconnect to the control server and still exchange encrypted traffic.
    headscale.systemctl("restart headscale.service")
    headscale.wait_for_unit("headscale.service")
    alice.wait_until_succeeds(f"ping -c 3 {bob_ip}")
    bob.wait_until_succeeds(f"ping -c 3 {alice_ip}")
    assert_hybrid(alice)
    assert_hybrid(bob)
  '';
}
