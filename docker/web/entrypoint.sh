#!/bin/sh
# Copy mode: a volume is mounted at /target, so copy the web build into it and exit.
# Serve mode (default): serve the web build with Caddy under /app/.
set -e

if [ -d /target ]; then
  find /target -mindepth 1 -delete
  cp -r /webapp/. /target/
  echo "Copied the web app to /target."
  exit 0
fi

exec caddy run --config /etc/caddy/Caddyfile --adapter caddyfile
