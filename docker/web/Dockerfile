# The web build of the waiter app as a data image: on start it copies the files into /target
# (a volume shared with the reverse proxy) and exits. No emulation is needed to build it for
# several architectures, it only copies files.
FROM busybox:stable
COPY build/web /webapp
CMD ["sh", "-c", "find /target -mindepth 1 -delete && cp -r /webapp/. /target/"]
