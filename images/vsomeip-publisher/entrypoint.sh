#!/bin/sh
set -e

UNICAST="${SD_SERVICE_HOST:-127.0.0.1}"

sed "s/{{UNICAST}}/${UNICAST}/g" /etc/vsomeip/vsomeip.json.tmpl \
    > /etc/vsomeip/vsomeip.json

exec /app/build/vsomeip-publisher
