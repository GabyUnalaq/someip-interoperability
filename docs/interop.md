# Cross-Stack SOME/IP-SD Interoperability

This document describes two bugs in opensomeip's Service Discovery implementation
that prevent it from discovering services offered by vsomeip, and the minimal fixes
needed to make both stacks interoperate.

The fixes are **symmetric**: both the serializer and deserializer are corrected
together, so opensomeip↔opensomeip communication remains unchanged. Only
opensomeip↔vsomeip (which was broken) starts working.

---

## Background

SOME/IP-SD (Service Discovery) uses multicast UDP to advertise services. When a
server starts, it sends an **OfferService** SD message containing an
`IPv4EndpointOption` that tells clients the IP address and port to use for
requests. The client parses this option to know where to connect.

vsomeip follows the AUTOSAR SOME/IP-SD specification for this option. opensomeip
has two deviations that cancel each other internally but break against vsomeip.

---

## Bug 1 — Bounds check rejects vsomeip's OfferService

### What happens

When opensomeip's SD client receives an OfferService from vsomeip, the
`IPv4EndpointOption` is silently discarded and the offer is ignored. No error is
logged; discovery simply times out.

### Root cause

`SdOption::deserialize` reads the common option header (Length + Type + Reserved)
and advances the buffer offset past all four bytes, including the Reserved byte:

```cpp
// SdOption::deserialize
length_ = /* read 2 bytes */;  offset += 2;
type_   = data[offset++];
offset++;  // skip reserved byte
```

`IPv4EndpointOption::deserialize` then checks:

```cpp
if (offset + length_ > data.size())
    return false;
```

At this point only 8 bytes of option payload remain in the buffer
(IPv4 address + reserved + protocol + port). But vsomeip puts `length_ = 9` on the
wire, following AUTOSAR TR-SOMEIP §4.1.2.3, which counts the reserved byte *after*
the Type field as part of the option body. Since `offset + 9 > offset + 8`, the
check fails and the option is dropped.

opensomeip itself serializes `length_ = 8` (not counting that reserved byte),
which is why opensomeip↔opensomeip works: both sides agree on the convention even
though it deviates from AUTOSAR.

### Fix

Replace the variable `length_` with the hardcoded expected byte count:

```cpp
// Before
if (offset + length_ > data.size())

// After
if (offset + 8U > data.size())
```

The fix is scoped to `IPv4EndpointOption::deserialize` only (not
`IPv4MulticastOption::deserialize`) using a sed range match:

```bash
sed -i \
  '/bool IPv4EndpointOption::deserialize/,/bool IPv4MulticastOption::deserialize/ \
   s/if (offset + length_ > data\.size())/if (offset + 8U > data.size())/' \
  src/sd/sd_message.cpp
```

---

## Bug 2 — Byte order of the IPv4 address and port

### What happens

After applying Bug 1's fix, discovery proceeds but connects to the wrong address.
For example, a server at `10.10.10.20` on port `30510` is seen as `20.10.10.10`
on port `11895`. The subscriber sends requests to the wrong host and times out.

### Root cause

opensomeip stores the IPv4 address as `addr.s_addr` assigned directly from
`inet_aton` / `inet_pton`:

```cpp
// set_ipv4_address_from_string
ipv4_address_ = addr.s_addr;
```

On a little-endian x86 host, `addr.s_addr` for `10.10.10.20` is the 32-bit
integer `0x140A0A0A` — the four address bytes are already in network byte order
*in memory*, but the integer value is little-endian.

The serializer then shifts this integer MSB-first:

```cpp
data.push_back((ipv4_address_ >> 24) & 0xFF);  // emits 0x14 = 20  ← wrong
data.push_back((ipv4_address_ >> 16) & 0xFF);  // emits 0x0A = 10
data.push_back((ipv4_address_ >>  8) & 0xFF);  // emits 0x0A = 10
data.push_back( ipv4_address_        & 0xFF);  // emits 0x0A = 10
```

This puts `20.10.10.10` on the wire instead of `10.10.10.20`.

The deserializer reassembles with the same MSB-first convention:

```cpp
ipv4_address_ = (data[offset] << 24) | (data[offset+1] << 16) | ...;
```

When reading opensomeip's own (reversed) bytes, the two errors cancel and the
correct address is recovered. When reading vsomeip's correct AUTOSAR NBO bytes,
the deserializer produces a byte-swapped address.

The port has the same problem: the serializer calls `someip_htons(port_)` before
emitting bytes, double-swapping an already host-order value; the deserializer calls
`someip_ntohs` on the reconstructed value, double-swapping again.

### Fix

Serialize the address LSB-first so the wire bytes match NBO; deserialize
LSB-first to reconstruct `addr.s_addr` correctly. Remove the redundant
`someip_htons`/`someip_ntohs` calls for the port.

**Serialize (IPv4EndpointOption::serialize):**

```cpp
// Before — MSB-first, produces reversed bytes on little-endian
data.push_back((ipv4_address_ >> 24) & 0xFF);
data.push_back((ipv4_address_ >> 16) & 0xFF);
data.push_back((ipv4_address_ >>  8) & 0xFF);
data.push_back( ipv4_address_        & 0xFF);

uint16_t const network_port = someip_htons(port_);
data.push_back((network_port >> 8) & 0xFF);
data.push_back( network_port       & 0xFF);

// After — LSB-first, wire bytes are correct NBO
data.push_back( ipv4_address_        & 0xFF);
data.push_back((ipv4_address_ >>  8) & 0xFF);
data.push_back((ipv4_address_ >> 16) & 0xFF);
data.push_back((ipv4_address_ >> 24) & 0xFF);

data.push_back((port_ >> 8) & 0xFF);
data.push_back( port_       & 0xFF);
```

**Deserialize (IPv4EndpointOption::deserialize):**

```cpp
// Before — MSB-first assembly, reads vsomeip's correct NBO as byte-swapped
ipv4_address_ = (data[offset]   << 24) |
                (data[offset+1] << 16) |
                (data[offset+2] <<  8) |
                 data[offset+3];

auto network_port = (data[offset] << 8) | data[offset+1];
port_ = someip_ntohs(network_port);

// After — LSB-first assembly, reconstructs addr.s_addr correctly
ipv4_address_ =  data[offset]          |
                (data[offset+1] <<  8) |
                (data[offset+2] << 16) |
                (data[offset+3] << 24);

port_ = (data[offset] << 8) | data[offset+1];
```

**Why the symmetric fix preserves opensomeip↔opensomeip:**
Both the sender and receiver swap in the same direction. The wire bytes change
(from reversed to correct NBO), but both sides decode what the other encodes, so
the end result — the recovered IP address — is identical before and after the fix.

---

## Files changed

| File | Change |
|------|--------|
| `images/opensomeip-base/Dockerfile` | Adds `python3`, runs `sed` + `fix_interop.py` during build |
| `images/opensomeip-base/fix_interop.py` | Python script applying the 4 byte-order replacements in `sd_message.cpp` |

The `sed` command for Bug 1 and the `fix_interop.py` script for Bug 2 are applied
once at image build time and do not affect the opensomeip source repository.
