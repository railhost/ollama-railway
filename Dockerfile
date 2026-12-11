# Ollama for Railway.
# Takes the official Ollama image, pinned to a release tag, and keeps only what
# runs on a CPU: Railway has no GPUs, and the CUDA, ROCm and Vulkan libraries
# make up most of the upstream image's 3.4 GB. The update workflow
# (.github/workflows/update.yml) bumps both versions after a smoke test.
#
# Ollama has no login of its own, so it listens on localhost only. Caddy sits in
# front on $PORT and lets a request through only with the API key
# (Caddyfile). docker-entrypoint.sh runs both and pulls the starting models.
ARG OLLAMA_VERSION=0.40.22
ARG CADDY_VERSION=2.11.9

FROM ollama/ollama:${OLLAMA_VERSION} AS ollama
RUN cd /usr/lib/ollama \
    && rm -rf cuda* rocm* vulkan* mlx_cuda* \
    && echo "Kept in /usr/lib/ollama:" && ls /usr/lib/ollama

FROM caddy:${CADDY_VERSION} AS caddy

FROM ubuntu:24.04
ARG OLLAMA_VERSION

# The same runtime packages as the upstream image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libvulkan1 libopenblas0 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ollama /usr/bin/ollama /usr/bin/ollama
COPY --from=ollama /usr/lib/ollama /usr/lib/ollama
COPY --from=caddy /usr/bin/caddy /usr/bin/caddy
COPY Caddyfile /etc/caddy/Caddyfile
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

RUN useradd --system --create-home --home-dir /home/ollama --shell /usr/sbin/nologin ollama \
    && chmod +x /usr/local/bin/docker-entrypoint.sh \
    && echo "$OLLAMA_VERSION" > /etc/ollama-version

# Ollama listens on localhost; only Caddy is reachable from outside.
# Models live on the Railway volume at /data, so redeploys keep them.
ENV PORT=8080 \
    DATA_DIR=/data \
    OLLAMA_HOST=127.0.0.1:11434 \
    OLLAMA_MODELS=/data/models \
    HOME=/home/ollama

EXPOSE 8080
ENTRYPOINT ["docker-entrypoint.sh"]
