FROM ubuntu:22.04 AS builder

ARG OPENSOMEIP_REF=main

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        cmake \
        clang \
        git \
        ca-certificates \
        python3 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

RUN git clone --depth 1 --branch ${OPENSOMEIP_REF} \
        https://github.com/vtz/opensomeip.git .

# Fix cross-stack interop with vsomeip:
#   1. Bounds check: vsomeip uses length=9 (AUTOSAR) but opensomeip expects 8 —
#      only in IPv4EndpointOption::deserialize (sed range keeps others intact).
#   2. Byte-order: opensomeip serializes/deserializes addr.s_addr MSB-first which
#      accidentally cancels within opensomeip but breaks against vsomeip's correct
#      AUTOSAR NBO. fix_interop.py reverses all 4 affected lines symmetrically so
#      opensomeip<->opensomeip keeps working and vsomeip<->opensomeip also works.
COPY fix_interop.py /tmp/fix_interop.py
RUN sed -i \
    '/bool IPv4EndpointOption::deserialize/,/bool IPv4MulticastOption::deserialize/ \
     s/if (offset + length_ > data\.size())/if (offset + 8U > data.size())/' \
    src/sd/sd_message.cpp \
    && python3 /tmp/fix_interop.py

RUN cmake -B build \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DBUILD_TESTS=OFF \
        -DBUILD_EXAMPLES=OFF \
        -DSOMEIP_DEV_TOOLS=OFF \
    && cmake --build build \
    && cmake --install build

# ── Runtime image ─────────────────────────────────────────────────────────────
FROM ubuntu:22.04

RUN apt-get update && apt-get install -y --no-install-recommends \
        libstdc++6 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /usr/local/lib/libopensomeip* /usr/local/lib/
COPY --from=builder /usr/local/include/someip/     /usr/local/include/someip/

RUN ldconfig
