#!/usr/bin/env bash
# scripts/incus/apply.sh
#
# Loads container images into Incus VMs and applies the Ankaios manifest.
#
# Topology:
#   vm1 (agent_A): opensomeip-subscriber — discovers and polls service 0x0001 via SD
#   vm2 (agent_B): vsomeip-publisher     — offers service 0x0001 via SOME/IP-SD
#
# Prerequisites:
#   - Images built: make build
#   - VMs running:  scripts/incus/setup.sh  (called by make start)

set -euo pipefail

VM1=vm1
VM2=vm2

VM1_IP=$(incus list "${VM1}" --format csv -c 4 | grep -oP '\b\d+\.\d+\.\d+\.\d+\b' | head -1)
VM2_IP=$(incus list "${VM2}" --format csv -c 4 | grep -oP '\b\d+\.\d+\.\d+\.\d+\b' | head -1)

echo "[apply] VM1 (agent_A — subscriber): ${VM1_IP}"
echo "[apply] VM2 (agent_B — publisher):  ${VM2_IP}"

echo "[apply] Loading images into VMs..."
podman save opensomeip-subscriber:latest | incus exec "${VM1}" -- podman load
podman save vsomeip-publisher:latest     | incus exec "${VM2}" -- podman load

echo "[apply] Applying Ankaios manifest..."
sed -e "s/{{VM1_IP}}/${VM1_IP}/g" -e "s/{{VM2_IP}}/${VM2_IP}/g" \
    ankaios/manifest.yaml | \
    ank -s "https://${VM1_IP}:25551" --insecure apply -

echo ""
echo "════════════════════════════════════════════════"
echo " Interoperability demo is running"
echo "════════════════════════════════════════════════"
echo " Watch logs:"
echo "  $ incus exec ${VM1} -- ank logs -f subscriber"
echo "  $ incus exec ${VM1} -- ank logs -f publisher"
echo "════════════════════════════════════════════════"
echo " Tear down:  make stop"
echo "════════════════════════════════════════════════"
