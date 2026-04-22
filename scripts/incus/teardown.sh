#!/usr/bin/env bash
# scripts/incus/teardown.sh
#
# Stops and deletes the Incus VMs and bridge network created by setup.sh.
#
# Run with: scripts/incus/teardown.sh

set -euo pipefail

NETWORK=someip-net
VM1=vm1
VM2=vm2

# ── Remove iptables FORWARD rules ────────────────────────────────────────────
echo "[incus] Removing iptables FORWARD rules for ${NETWORK}..."
sudo iptables-legacy -D FORWARD -i "${NETWORK}" -j ACCEPT 2>/dev/null || true
sudo iptables-legacy -D FORWARD -o "${NETWORK}" -j ACCEPT 2>/dev/null || true
sudo iptables -D FORWARD -i "${NETWORK}" -j ACCEPT 2>/dev/null || true
sudo iptables -D FORWARD -o "${NETWORK}" -j ACCEPT 2>/dev/null || true

# ── Stop and delete VMs ───────────────────────────────────────────────────────
for VM in "${VM1}" "${VM2}"; do
    if incus list --format csv | grep -q "^${VM},"; then
        echo "[incus] Stopping ${VM}..."
        incus stop "${VM}" --force 2>/dev/null || true
        echo "[incus] Deleting ${VM}..."
        incus delete "${VM}"
    else
        echo "[incus] ${VM} not found, skipping."
    fi
done

# ── Delete network ────────────────────────────────────────────────────────────
if incus network list --format csv | grep -q "^${NETWORK},"; then
    echo "[incus] Deleting network ${NETWORK}..."
    incus network delete "${NETWORK}"
else
    echo "[incus] Network ${NETWORK} not found, skipping."
fi

echo "[incus] Done."
