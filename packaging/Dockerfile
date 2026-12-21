ARG BASE_IMAGE=alpine:3.23
FROM ${BASE_IMAGE}
RUN apk add --no-cache ca-certificates su-exec
COPY --chmod=755 qbittorrent-nox /usr/bin/qbittorrent-nox
COPY --chmod=755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
ENV PUID=1000 PGID=1000 WEBUI_PORT=8080 UMASK=002
VOLUME ["/config", "/downloads"]
EXPOSE 8080/tcp 6881/tcp 6881/udp
STOPSIGNAL SIGTERM
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
