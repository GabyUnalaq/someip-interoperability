FROM vsomeip-base:latest

WORKDIR /app

COPY CMakeLists.txt .
COPY src/ src/

RUN cmake -B build -DCMAKE_BUILD_TYPE=Release \
    && cmake --build build

COPY config/vsomeip.json.tmpl /etc/vsomeip/vsomeip.json.tmpl
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENV VSOMEIP_CONFIGURATION=/etc/vsomeip/vsomeip.json
ENV VSOMEIP_APPLICATION_NAME=vsomeip-publisher

CMD ["/entrypoint.sh"]
