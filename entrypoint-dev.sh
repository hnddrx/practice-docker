#!/bin/bash
set -e

DEV_FLAGS="${ODOO_DEV_FLAGS:-all}"
WORKERS="${ODOO_WORKERS:-0}"

if [ "$WORKERS" != "0" ] && [[ ",$DEV_FLAGS," == *",all,"* || ",$DEV_FLAGS," == *",reload,"* ]]; then
    echo "[entrypoint-dev] ODOO_WORKERS=$WORKERS set — dropping 'reload' from dev flags"
    DEV_FLAGS=$(echo "$DEV_FLAGS" | \
        sed -e 's/\ball\b/xml,qweb,werkzeug/' \
            -e 's/\breload\b//' \
            -e 's/,,*/,/g' \
            -e 's/^,//' \
            -e 's/,$//')
fi

EXTRA_ARGS=()

if [ -n "$DEV_FLAGS" ]; then
    EXTRA_ARGS+=(--dev="$DEV_FLAGS")
fi

if [ "$WORKERS" != "0" ]; then
    EXTRA_ARGS+=(--workers="$WORKERS")
fi

if [ "${DEBUGPY_ENABLE:-true}" = "true" ]; then
    echo "[entrypoint-dev] starting Odoo under debugpy on port ${DEBUGPY_PORT:-5678}"

    exec python3 -m debugpy \
        --listen 0.0.0.0:${DEBUGPY_PORT:-5678} \
        /usr/bin/odoo \
        -c /etc/odoo/odoo.conf \
        "${EXTRA_ARGS[@]}" \
        "$@"
else
    echo "[entrypoint-dev] starting Odoo"

    exec odoo \
        -c /etc/odoo/odoo.conf \
        "${EXTRA_ARGS[@]}" \
        "$@"
fi