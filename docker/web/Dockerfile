# The web build of the waiter app. The image works in two ways:
#
# - Serve (default): Caddy serves the app itself on port 80 under /app/
#   (http://<host>:<port>/app/). The container keeps running, so updates work with a normal
#   `docker compose pull && docker compose up -d`.
# - Copy: if a volume is mounted at /target (as in bonflow-server's compose with
#   COMPOSE_PROFILES=web), the files are copied into it and the container exits, as before.
#
# No RUN steps, so building it for several architectures needs no emulation.
FROM caddy:2-alpine
COPY build/web /webapp
COPY docker/web/Caddyfile /etc/caddy/Caddyfile
COPY --chmod=755 docker/web/entrypoint.sh /usr/local/bin/bonflow-web
EXPOSE 80
CMD ["/usr/local/bin/bonflow-web"]
