FROM golang@sha256:ea30e25680a5470bac02b08bb0e0a735fb75bd0ab7d431b9b95ee0abef362586 AS builder

WORKDIR /workspace
ENV CGO_ENABLED=0 GOOS=linux GOMAXPROCS=2
COPY go.mod go.sum ./
RUN go mod download && go mod verify
COPY cmd/ cmd/
COPY internal/ internal/
COPY public/ public/
COPY tools/genstatic.go tools/genstatic.go
RUN go run -mod=readonly ./tools/genstatic.go public public \
    && go test -mod=readonly ./... \
    && go build -mod=readonly -trimpath -buildvcs=false -ldflags="-s -w" -o /out/q3 ./cmd/q3
COPY tools/download-assets.sh tools/test-download-assets.sh tools/
RUN sh tools/test-download-assets.sh

FROM alpine@sha256:0f49f331d9212aff11b932863be4eb01cdf962969aa86dab7d1ee21ac6f5f52b AS engine
ARG IOQ3_COMMIT=52088b9eae247d8e321c8dc1fb49a879652854f9
ARG IOQ3_SOURCE_SHA256=865d50e632a4d30366c465da96cfcf9067fe2d2abca6496f51b000197378bf85
RUN apk add --no-cache build-base cmake ca-certificates
WORKDIR /src
RUN wget -O /tmp/ioq3.tar.gz "https://codeload.github.com/ioquake/ioq3/tar.gz/${IOQ3_COMMIT}" \
    && echo "${IOQ3_SOURCE_SHA256}  /tmp/ioq3.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/ioq3.tar.gz --strip-components=1 -C /src
RUN cmake -S /src -B /build -DCMAKE_BUILD_TYPE=Release \
        -DBUILD_STANDALONE=ON -DBUILD_CLIENT=OFF -DBUILD_SERVER=ON \
        -DBUILD_GAME_LIBRARIES=OFF -DBUILD_GAME_QVMS=OFF \
        -DBUILD_RENDERER_OPENGL1=OFF -DBUILD_RENDERER_OPENGL2=OFF \
    && cmake --build /build --parallel 2 --target ioq3ded \
    && find /build -type f -name 'ioq3ded*' -perm -111 -exec cp {} /usr/local/bin/ioq3ded ';' \
    && test -x /usr/local/bin/ioq3ded

FROM alpine@sha256:0f49f331d9212aff11b932863be4eb01cdf962969aa86dab7d1ee21ac6f5f52b
RUN apk add --no-cache ca-certificates curl
COPY --from=builder /workspace/tools/download-assets.sh /usr/local/bin/download-assets
RUN chmod 0755 /usr/local/bin/download-assets
COPY --from=builder /out/q3 /usr/local/bin/q3
COPY --from=engine /usr/local/bin/ioq3ded /usr/local/bin/ioq3ded
ENTRYPOINT ["/usr/local/bin/q3"]
