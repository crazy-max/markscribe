# syntax=docker/dockerfile:1

# renovate: datasource=docker depName=golang versioning=docker
ARG GO_VERSION="1.27"
# renovate: datasource=docker depName=tonistiigi/xx versioning=docker
ARG XX_VERSION="1.10.0"

# renovate: datasource=github-releases depName=golangci/golangci-lint
ARG GOLANGCI_LINT_VERSION=v2.15.0
# renovate: datasource=go depName=github.com/crazy-max/gopls-analyzers
ARG GOPLS_ANALYZERS_VERSION=v0.3.0

FROM --platform=$BUILDPLATFORM golangci/golangci-lint:${GOLANGCI_LINT_VERSION}-alpine AS golangci-lint

FROM --platform=$BUILDPLATFORM tonistiigi/xx:${XX_VERSION} AS xx

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS base
WORKDIR /src
ENV CGO_ENABLED=0

FROM base AS lint
RUN --mount=type=bind,target=. \
  --mount=type=cache,target=/go/pkg/mod \
  --mount=type=cache,target=/root/.cache,id=lint-cache \
  --mount=from=golangci-lint,source=/usr/bin/golangci-lint,target=/usr/bin/golangci-lint \
  golangci-lint run ./...

FROM base AS gopls-analyzers
ARG GOPLS_ANALYZERS_VERSION
RUN --mount=type=cache,target=/go/pkg/mod \
  --mount=type=cache,target=/root/.cache \
  GOTOOLCHAIN=auto GOBIN=/out go install github.com/crazy-max/gopls-analyzers/cmd/gopls-analyzers@${GOPLS_ANALYZERS_VERSION}

FROM base AS gopls-analyze
RUN --mount=type=bind,target=. \
  --mount=type=cache,target=/go/pkg/mod \
  --mount=type=cache,target=/root/.cache,id=gopls-cache \
  --mount=from=gopls-analyzers,source=/out/gopls-analyzers,target=/usr/bin/gopls-analyzers \
  gopls-analyzers -list-analyzers && \
  go vet -vettool=/usr/bin/gopls-analyzers -exclude-generated ./...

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

FROM base AS version
RUN apk add --no-cache git
ARG GIT_FETCH_HISTORY=0
RUN --mount=target=.,rw <<EOT
  set -eu
  if [ "$GIT_FETCH_HISTORY" = 1 ]; then
    if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
      git fetch --unshallow --tags origin
    else
      git fetch --tags origin
    fi
  fi
  version=$(git describe --match 'v[0-9]*' --dirty='.m' --always --tags)
  echo "$version" | tee /tmp/.version
EOT

FROM base AS build
COPY --from=xx / /
RUN apk add --no-cache file
ARG TARGETPLATFORM
RUN --mount=type=bind,target=. \
    --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
  xx-go build -trimpath -o /out/markscribe . && xx-verify --static /out/markscribe

FROM scratch AS binary-unix
COPY --link --from=build /out/markscribe /

FROM scratch AS binary-windows
COPY --link --from=build /out/markscribe /markscribe.exe

FROM binary-unix AS binary-darwin
FROM binary-unix AS binary-linux
FROM binary-$TARGETOS AS binary
# enable scanning for this stage
ARG BUILDKIT_SBOM_SCAN_STAGE=true

FROM base AS build-artifact
RUN apk add --no-cache bash tar zip
WORKDIR /work
ARG TARGETOS
ARG TARGETARCH
ARG TARGETVARIANT
RUN --mount=type=bind,target=/src \
    --mount=type=bind,from=binary,target=/build \
    --mount=type=bind,from=version,source=/tmp/.version,target=/tmp/.version <<EOT
  set -ex
  mkdir /out
  version=$(cat /tmp/.version)
  cp /build/* /src/LICENSE /src/README.md .
  if [ "$TARGETOS" = "windows" ]; then
    zip -r "/out/markscribe_${version#v}_${TARGETOS}_${TARGETARCH}${TARGETVARIANT}.zip" .
  else
    tar -czvf "/out/markscribe_${version#v}_${TARGETOS}_${TARGETARCH}${TARGETVARIANT}.tar.gz" .
  fi
EOT

FROM scratch AS artifact
COPY --link --from=build-artifact /out /

FROM scratch AS artifacts
FROM base AS releaser
RUN apk add --no-cache bash coreutils
WORKDIR /out
RUN --mount=from=artifacts,source=.,target=/artifacts <<EOT
  set -e
  cp /artifacts/**/* /out/ 2>/dev/null || cp /artifacts/* /out/
  sha256sum -b markscribe_* > ./checksums.txt
  sha256sum -c --strict checksums.txt
EOT

FROM scratch AS release
COPY --link --from=releaser /out /

FROM scratch AS image
COPY --from=base /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=binary /markscribe /usr/local/bin/markscribe
ENTRYPOINT ["/usr/local/bin/markscribe"]
