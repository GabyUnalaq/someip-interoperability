FROM ubuntu:22.04

ARG VSOMEIP_VERSION=3.5.5

ENV DEBIAN_FRONTEND=noninteractive

# Install build dependencies
RUN apt-get update && apt-get install -y \
    build-essential \
    cmake \
    git \
    libboost-all-dev \
    && rm -rf /var/lib/apt/lists/*

# Clone and build vsomeip
RUN git clone --branch ${VSOMEIP_VERSION} --depth 1 \
    https://github.com/COVESA/vsomeip.git /tmp/vsomeip

RUN cmake -S /tmp/vsomeip -B /tmp/vsomeip/build \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DENABLE_SIGNAL_HANDLING=1 \
    && cmake --build /tmp/vsomeip/build \
    && cmake --install /tmp/vsomeip/build \
    && rm -rf /tmp/vsomeip

# Build the examples separately (they're not installed by default)
RUN git clone --branch ${VSOMEIP_VERSION} --depth 1 \
    https://github.com/COVESA/vsomeip.git /tmp/vsomeip \
    && cmake -S /tmp/vsomeip -B /tmp/vsomeip/build \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DENABLE_SIGNAL_HANDLING=1 \
    && cmake --build /tmp/vsomeip/build --target examples \
    && cp /tmp/vsomeip/build/examples/notify-sample \
          /tmp/vsomeip/build/examples/subscribe-sample \
          /usr/local/bin/ \
    && rm -rf /tmp/vsomeip

# Make shared libs findable
RUN ldconfig

# vsomeip expects a runtime dir for unix domain sockets
RUN mkdir -p /tmp/vsomeip