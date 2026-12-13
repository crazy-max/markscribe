# syntax=docker/dockerfile:1

# renovate: datasource=docker depName=golang versioning=docker
ARG GO_VERSION="1.26"
# renovate: datasource=docker depName=tonistiigi/xx versioning=docker
ARG XX_VERSION="1.10.0"

FROM --platform=$BUILDPLATFORM tonistiigi/xx:${XX_VERSION} AS xx

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS base
WORKDIR /src
ENV CGO_ENABLED=0

FROM base AS test
ENV CGO_ENABLED=1
RUN apk add --no-cache gcc musl-dev
RUN --mount=type=bind,target=. \
    --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build <<EOT
  set -ex
  go test -v -coverprofile=/tmp/coverage.txt -covermode=atomic -race ./...
  go tool cover -func=/tmp/coverage.txt
EOT

FROM scratch AS test-coverage
COPY --from=test /tmp/coverage.txt /

FROM base AS build
COPY --from=xx / /
RUN apk add --no-cache file
ARG TARGETPLATFORM
RUN --mount=type=bind,target=. \
    --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
  xx-go build -trimpath -o /out/markscribe . && xx-verify --static /out/markscribe

FROM scratch AS binary
COPY --from=build /out/ /

FROM scratch AS image
COPY --from=base /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=binary /markscribe /usr/local/bin/markscribe
ENTRYPOINT ["/usr/local/bin/markscribe"]
