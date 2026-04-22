#!/usr/bin/env bash
# scripts/incus/setup.sh
#
# Creates two Incus VMs connected to a shared L2 bridge, simulating two ECUs.
#
#   vm1 (10.10.10.x, ecu1)          vm2 (10.10.10.y, ecu2)
#          |                                 |
#       enp5s0                            enp5s0
#          |                                 |
#          └──────── someip-net (bridge) ────┘
#                    host: 10.10.10.1/24
#
# Requires: incus, qemu-system-x86
#   sudo apt-get install incus qemu-system-x86
#   sudo usermod -aG incus-admin $USER   (then open a new terminal)

set -euo pipefail

silent() {
    local out
    if ! out=$("$@" 2>&1); then
        echo "ERROR: command failed: $*" >&2
        echo "$out" >&2
        exit 1
    fi
}

NETWORK=someip-net
HOST_IP=10.10.10.1/24
VM1=vm1
VM2=vm2
IMAGE=images:ubuntu/24.04
VM_PACKAGES="iputils-ping tcpdump iproute2 podman curl"

if ! command -v incus &>/dev/null; then
    echo "ERROR: incus not found." >&2
    echo "  sudo apt-get install incus qemu-system-x86" >&2
    exit 1
fi

if ! incus info &>/dev/null; then
    echo "ERROR: cannot talk to incus daemon." >&2
    echo "  sudo usermod -aG incus-admin \$USER" >&2
    exit 1
fi

if incus list --format csv | grep -q "^${VM1},"; then
    echo "ERROR: ${VM1} already exists. Run 'scripts/incus/teardown.sh' first." >&2
    exit 1
fi

echo "[incus] Creating bridge network ${NETWORK} (${HOST_IP})..."
if incus network list --format csv | grep -q "^${NETWORK},"; then
    echo "[incus] Network ${NETWORK} already exists, reusing."
else
    silent incus network create "${NETWORK}" \
        ipv4.address="${HOST_IP}" \
        ipv4.nat=true \
        ipv6.address=none
fi

echo "[incus] Adding iptables FORWARD rules for ${NETWORK}..."
sudo iptables-legacy -I FORWARD -i "${NETWORK}" -j ACCEPT
sudo iptables-legacy -I FORWARD -o "${NETWORK}" -j ACCEPT
sudo iptables -I FORWARD -i "${NETWORK}" -j ACCEPT
sudo iptables -I FORWARD -o "${NETWORK}" -j ACCEPT

echo "[incus] Launching ${VM1}..."
silent incus launch "${IMAGE}" "${VM1}" --vm -n "${NETWORK}"

echo "[incus] Launching ${VM2}..."
silent incus launch "${IMAGE}" "${VM2}" --vm -n "${NETWORK}"

echo "[incus] Waiting for VMs to get IPs (this can take ~30s)..."
for VM in "${VM1}" "${VM2}"; do
    IP=""
    for i in $(seq 1 60); do
        IP=$(incus list "${VM}" --format csv -c 4 2>/dev/null | grep -oP '\b\d+\.\d+\.\d+\.\d+\b' | head -1 || true)
        if [[ -n "$IP" ]]; then
            echo "[incus]   ${VM}: ${IP}"
            break
        fi
        sleep 2
    done
    if [[ -z "$IP" ]]; then
        echo "ERROR: ${VM} did not get an IP after 120s." >&2
        exit 1
    fi
done

echo "[incus] Installing tools inside VMs..."
for VM in "${VM1}" "${VM2}"; do
    echo "[incus]   ${VM}: waiting for internet connectivity..."
    CONNECTED=false
    for i in $(seq 1 20); do
        if incus exec "${VM}" -- nc -zw3 clients3.google.com 443 > /dev/null 2>&1; then
            CONNECTED=true
            break
        fi
        sleep 3
    done
    if [[ "${CONNECTED}" != "true" ]]; then
        echo "ERROR: ${VM} cannot reach internet after 60s." >&2
        exit 1
    fi

    silent incus exec "${VM}" -- apt-get -o Acquire::ForceIPv4=true update -qq
    silent incus exec "${VM}" -- apt-get -o Acquire::ForceIPv4=true install -y -qq ${VM_PACKAGES}

    echo "[incus]   ${VM}: installing Ankaios..."
    silent incus exec "${VM}" -- bash -c \
        "curl -sfL https://github.com/eclipse-ankaios/ankaios/releases/latest/download/install.sh | bash -"
done

echo "[incus] Disabling NAT on ${NETWORK} (required for SOME/IP multicast)..."
silent incus network set "${NETWORK}" ipv4.nat=false

VM1_IP=$(incus list "${VM1}" --format csv -c 4 | grep -oP '\b\d+\.\d+\.\d+\.\d+\b' | head -1)
VM2_IP=$(incus list "${VM2}" --format csv -c 4 | grep -oP '\b\d+\.\d+\.\d+\.\d+\b' | head -1)

echo "[ankaios] Configuring ${VM1} (ank-server + agent_A)..."
silent incus exec "${VM1}" -- bash -c "cat > /etc/ankaios/ank-server.conf <<'EOF'
version = 'v1'
startup_manifest = '/etc/ankaios/state.yaml'
address = '0.0.0.0:25551'
insecure = true
EOF"
silent incus exec "${VM1}" -- bash -c "cat > /etc/ankaios/ank-agent.conf <<'EOF'
version = 'v1'
name = 'agent_A'
server_url = 'https://127.0.0.1:25551'
insecure = true
EOF"
silent incus exec "${VM1}" -- systemctl enable --now ank-server ank-agent

echo "[ankaios] Configuring ${VM2} (agent_B → ${VM1_IP})..."
silent incus exec "${VM2}" -- bash -c "cat > /etc/ankaios/ank-agent.conf <<'EOF'
version = 'v1'
name = 'agent_B'
server_url = 'https://${VM1_IP}:25551'
insecure = true
EOF"
silent incus exec "${VM2}" -- systemctl enable --now ank-agent

echo "[ankaios] Copying ankaios-clean.sh into VMs..."
for VM in "${VM1}" "${VM2}"; do
    incus file push scripts/ankaios-clean.sh "${VM}/usr/local/bin/ankaios-clean.sh"
    silent incus exec "${VM}" -- chmod +x /usr/local/bin/ankaios-clean.sh
done

echo "[ankaios] Waiting for agents to connect (5s)..."
sleep 5

cat <<EOF

=== Setup complete ===
  ${VM1}: ${VM1_IP}  (ecu1) — ank-server + agent_A
  ${VM2}: ${VM2_IP}  (ecu2) — agent_B

Run 'make start' to load images and start the demo,
or 'make stop' to tear everything down.
EOF
