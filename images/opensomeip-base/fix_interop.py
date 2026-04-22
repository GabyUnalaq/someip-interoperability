"""
Fix cross-stack byte-order bugs in IPv4EndpointOption.

opensomeip stores ipv4_address_ as addr.s_addr (network byte order in memory).
On little-endian x86, addr.s_addr for 10.10.10.202 is stored as 0xCA0A0A0A.

The existing code serializes by shifting that integer MSB-first (>>24, >>16, ...),
which sends bytes in REVERSE order (202.10.10.10 instead of 10.10.10.202).
The existing deserializer reassembles bytes the same wrong way, so
opensomeip<->opensomeip cancels out. vsomeip sends correct AUTOSAR NBO, which
the buggy deserializer reads as byte-swapped IP and port.

Fix: serialize LSB-first (correct NBO output from addr.s_addr on little-endian)
     and deserialize LSB-first (correct addr.s_addr reconstruction).
     Both sides change symmetrically, so opensomeip<->opensomeip still works.
     The same fix also makes vsomeip<->opensomeip work correctly.
"""

import sys

PATH = "src/sd/sd_message.cpp"

with open(PATH) as f:
    src = f.read()

replacements = [
    # 1. IPv4EndpointOption::serialize — IP: MSB-first -> LSB-first
    # Include the two comment lines that are unique to this function
    # (IPv4MulticastOption::serialize has a shorter comment, no second line).
    (
        "    // IPv4 Address (4 bytes, network byte order)\n"
        "    // ipv4_address_ is already in network byte order\n"
        "    data.push_back(static_cast<uint8_t>((ipv4_address_ >> 24U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>((ipv4_address_ >> 16U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>((ipv4_address_ >> 8U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>(ipv4_address_ & 0xFFU));\n",

        "    // IPv4 Address (4 bytes, network byte order)\n"
        "    // ipv4_address_ holds addr.s_addr: NBO bytes in memory (little-endian int).\n"
        "    // Serialize LSB-first so the wire bytes match network byte order (AUTOSAR).\n"
        "    data.push_back(static_cast<uint8_t>(ipv4_address_ & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>((ipv4_address_ >> 8U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>((ipv4_address_ >> 16U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>((ipv4_address_ >> 24U) & 0xFFU));\n",
    ),
    # 2. IPv4EndpointOption::serialize — port: remove htons double-swap
    (
        "    uint16_t const network_port = someip_htons(port_);\n"
        "    data.push_back(static_cast<uint8_t>((static_cast<uint32_t>(network_port) >> 8U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>(network_port & 0xFFU));\n",

        "    data.push_back(static_cast<uint8_t>((static_cast<uint32_t>(port_) >> 8U) & 0xFFU));\n"
        "    data.push_back(static_cast<uint8_t>(port_ & 0xFFU));\n",
    ),
    # 3. IPv4EndpointOption::deserialize — IP: MSB-first -> LSB-first
    # Include `offset += 4;` to distinguish from IPv4MulticastOption which uses
    # `offset += 5;` (skips the reserved byte inline instead of separately).
    (
        "    ipv4_address_ = (static_cast<uint32_t>(data[offset]) << 24U) |\n"
        "                    (static_cast<uint32_t>(data[offset + 1]) << 16U) |\n"
        "                    (static_cast<uint32_t>(data[offset + 2]) << 8U) |\n"
        "                    static_cast<uint32_t>(data[offset + 3]);\n"
        "    offset += 4;\n",

        "    ipv4_address_ = static_cast<uint32_t>(data[offset]) |\n"
        "                    (static_cast<uint32_t>(data[offset + 1]) << 8U) |\n"
        "                    (static_cast<uint32_t>(data[offset + 2]) << 16U) |\n"
        "                    (static_cast<uint32_t>(data[offset + 3]) << 24U);\n"
        "    offset += 4;\n",
    ),
    # 4. IPv4EndpointOption::deserialize — port: remove ntohs double-swap
    (
        "    auto const network_port = static_cast<uint16_t>((static_cast<uint32_t>(data[offset]) << 8U) |\n"
        "                                                    static_cast<uint32_t>(data[offset + 1]));\n"
        "    port_ = someip_ntohs(network_port);\n",

        "    port_ = static_cast<uint16_t>((static_cast<uint32_t>(data[offset]) << 8U) |\n"
        "                                  static_cast<uint32_t>(data[offset + 1]));\n",
    ),
]

for i, (old, new) in enumerate(replacements, 1):
    count = src.count(old)
    if count != 1:
        print(f"ERROR: fix {i} matched {count} times (expected 1)", file=sys.stderr)
        sys.exit(1)
    src = src.replace(old, new)
    print(f"Fix {i} applied.")

with open(PATH, "w") as f:
    f.write(src)

print("All interop fixes applied successfully.")
