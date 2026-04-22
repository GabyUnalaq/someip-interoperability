.PHONY: build start stop

# Build all container images.
# vsomeip-base and opensomeip-base are built first; the app images depend on them.
build:
	podman build -t vsomeip-base:latest          images/vsomeip-base/
	podman build -t vsomeip-publisher:latest     images/vsomeip-publisher/
	podman build -t opensomeip-base:latest       images/opensomeip-base/
	podman build -t opensomeip-subscriber:latest images/opensomeip-subscriber/

# Provision two Incus VMs and start the demo.
# setup.sh requires sudo for iptables rules and is called inline.
start:
	scripts/incus/setup.sh
	scripts/incus/apply.sh

# Tear down Incus VMs (stops all workloads).
stop:
	scripts/incus/teardown.sh
