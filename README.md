# SOME/IP Interoperability Demo

Demonstrates cross-stack SOME/IP-SD interoperability between **vsomeip** (COVESA)
and **opensomeip** (vtz), running as containers on two simulated ECUs managed by
**Eclipse Ankaios**.

## What it does

A vsomeip publisher on ECU 2 (vm2) advertises a service via SOME/IP-SD. An
opensomeip subscriber on ECU 1 (vm1) discovers it and polls for values
periodically. Both stacks use standard SOME/IP-SD multicast on `239.255.255.251`.

```
vm1 (agent_A)                      vm2 (agent_B)
┌──────────────────────┐           ┌──────────────────────┐
│  opensomeip          │  SD offer │  vsomeip             │
│  subscriber  ◄───────┼───────────┼── publisher          │
│              ─────── ┼──request──┼──►                   │
│              ◄───────┼──response─┼──                    │
└──────────────────────┘           └──────────────────────┘
          someip-net bridge (10.10.10.0/24)
```

## Prerequisites

- [Incus](https://linuxcontainers.org/incus/) and `qemu-system-x86` installed
- User in the `incus-admin` group (`sudo usermod -aG incus-admin $USER`)
- [Podman](https://podman.io/) installed on the host
- [Eclipse Ankaios](https://eclipse-ankaios.github.io/) CLI (`ank`) on the host

## Usage

```bash
# 1. Build all container images
make build

# 2. Provision the two Incus VMs and start the demo
#    (requires sudo for iptables rules during VM setup)
make start

# 3. Watch the subscriber receive values from the vsomeip publisher
incus exec vm1 -- ank logs -f subscriber

# 4. When done, tear everything down
make stop
```

`make start` provisions the VMs, installs Ankaios inside them, loads the images,
and applies the manifest. It is safe to run `make stop` at any point — it deletes
the VMs and the bridge network.

## Repository structure

```
images/
  vsomeip-base/          builds vsomeip 3.5.5 from source
  vsomeip-publisher/     offers service 0x0001 via vsomeip SD (runs on vm2)
  opensomeip-base/       builds opensomeip with interop fixes applied
  opensomeip-subscriber/ discovers and polls service 0x0001 via opensomeip SD (runs on vm1)
ankaios/
  manifest.yaml          Ankaios workload manifest ({{VM1_IP}}/{{VM2_IP}} placeholders)
scripts/
  incus/setup.sh         provisions two Incus VMs on a shared L2 bridge
  incus/teardown.sh      deletes the VMs and bridge
  incus/apply.sh         loads images into VMs and applies the Ankaios manifest
docs/
  interop.md             explains the two opensomeip SD bugs and the fixes
```

## Interoperability fixes

Out-of-the-box opensomeip cannot discover services offered by vsomeip. Two bugs
in opensomeip's `IPv4EndpointOption` implementation are responsible:

1. **Bounds check** — opensomeip rejects vsomeip's SD option because of a
   `length_` convention mismatch (vsomeip sends 9 per AUTOSAR; opensomeip expects 8).
2. **Byte order** — opensomeip serializes `addr.s_addr` with MSB-first shifts,
   reversing the IP bytes on the wire. Both stacks being wrong in the same way
   hides this bug in opensomeip↔opensomeip communication.

Both fixes are applied at image build time inside `images/opensomeip-base/` and do
not require changes to the running application. See [docs/interop.md](docs/interop.md)
for a detailed explanation with before/after code and the reasoning behind each fix.
