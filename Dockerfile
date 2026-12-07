# syntax=docker/dockerfile:1.7

FROM golang:1.27.4-bookworm AS build

WORKDIR /src

# main.go imports C and links to SoXR through pkg-config.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        pkg-config \
        libsoxr-dev \
    && rm -rf /var/lib/apt/lists/*

COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download

COPY . .

RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    set -eu; \
    CGO_ENABLED=1 go test ./...; \
    mkdir -p /out; \
    CGO_ENABLED=1 go build -trimpath -ldflags="-s -w" -o /out/sip-proxy .

FROM debian:bookworm-slim AS runtime

ENV LOG_FORMAT=json \
    LOG_LEVEL=info

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        libsoxr0 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build --chown=65532:65532 /out/sip-proxy /usr/local/bin/sip-proxy

USER 65532:65532

# SIP signalling. The application allocates RTP UDP ports dynamically;
# use host networking rather than Docker's fixed port publishing.
EXPOSE 5060/udp 8080/tcp

ENTRYPOINT ["/usr/local/bin/sip-proxy"]
CMD ["--port=5060", "--twilio-port=8080"]
