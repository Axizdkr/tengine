#
# Tengine container image, Alpine (musl) flavour.
#
# Based on the alibaba/tengine Dockerfile.alpine; adds modules from
# Axizdkr/tengine that are missing from the official image:
#   - headers-more (built statically)
#   - xslt / image_filter / geoip (+ stream_geoip) as dynamic modules
#
# Tengine sources are downloaded from GitHub — no local clone needed.
#
# docker build -f Dockerfile.alpine -t tengine:alpine-extra .
#

ARG BASE_IMAGE=alpine:3.22
ARG RUNTIME_IMAGE=alpine:3.22

ARG TENGINE_REPO=alibaba/tengine
ARG TENGINE_REF=3.2.0
#
# TENGINE_REF — what to build: a branch, a release tag, or a commit SHA.
# Defaults to the 3.2.0 release.
#
# Other options — uncomment the one you want in place of the line above:
#   ARG TENGINE_REF=master       # current 3.2.0-dev, nginx core 1.31.9
#   ARG TENGINE_REF=3.2.0-rc5    # latest 3.2.0 RC — closer to master, but pre-release
# Full tag list: https://github.com/alibaba/tengine/tags
# For full reproducibility you can also pin a commit SHA,
# e.g.: ARG TENGINE_REF=abc1234...
#

ARG HEADERS_MORE_VERSION=v0.40

FROM ${BASE_IMAGE} AS builder
ARG TENGINE_REPO
ARG TENGINE_REF
ARG HEADERS_MORE_VERSION

# cmake + g++ are needed by xquic, perl — by Tongsuo, curl — for source downloads.
# libxslt-dev / gd-dev / geoip-dev — for the added dynamic modules.
RUN apk add --no-cache \
        build-base cmake perl curl ca-certificates \
        linux-headers openssl-dev pcre2-dev zlib-dev \
        libxslt-dev gd-dev geoip-dev

# Tengine sources instead of COPY . . — a branch/tag archive from GitHub.
# TENGINE_REF may be a branch (master), a tag (3.1.0) or a commit SHA.
RUN set -eux; \
    curl -fL "https://github.com/${TENGINE_REPO}/archive/${TENGINE_REF}.tar.gz" \
        -o /tmp/tengine.tar.gz \
 && mkdir -p /usr/src/tengine \
 && tar -zxC /usr/src/tengine --strip-components=1 -f /tmp/tengine.tar.gz

WORKDIR /usr/src/tengine

# --libdir is set to the *final* install location: ngx_http_xquic_module
# registers it as the runtime path for libxquic.so.
RUN set -eux \
 && sh packages/build/fetch-deps.sh --outdir /tmp/deps \
 && sh packages/build/build-deps.sh \
        --srcdir /tmp/deps \
        --workdir /tmp/deps-build \
        --staging /tmp/deps-staging \
        --libdir /usr/lib/tengine \
        --datadir /usr/share/tengine

# Download headers-more and unpack it into modules/ of the source tree.
RUN set -eux \
 && curl -fL "https://github.com/openresty/headers-more-nginx-module/archive/${HEADERS_MORE_VERSION}.tar.gz" \
        -o /tmp/headers-more.tar.gz \
 && tar -zxC modules -f /tmp/headers-more.tar.gz

# Extra configure flags; appended AFTER the output of configure-args.sh,
# so the package prefix/paths/modules stay untouched.
RUN set -eux \
 && MORE_DIR="$(echo modules/headers-more-nginx-module-*)" \
 && printf '%s\n' \
        "--add-module=$(pwd)/${MORE_DIR}" \
        "--with-http_xslt_module=dynamic" \
        "--with-http_image_filter_module=dynamic" \
        "--with-http_geoip_module=dynamic" \
        "--with-stream_geoip_module=dynamic" \
        > /tmp/extra-args.txt

# ngx_backtrace_module requires backtrace() from execinfo.h, which musl does
# not have — its config breaks configure; hence TENGINE_WITH_BACKTRACE=no,
# and -Werror from auto/cc/gcc is relaxed the same way the packages do it.
RUN set -eux \
 && . /tmp/deps-build/deps-env.sh \
 && export TENGINE_LIBDIR=/usr/lib \
 && export TENGINE_WITH_BACKTRACE=no \
 && ./configure \
        $(sh packages/build/configure-args.sh) \
        $(cat /tmp/extra-args.txt) \
        --with-cc-opt="-Wno-error" \
        --with-ld-opt="$(sh packages/build/configure-args.sh --print-ld-opt)" \
        --with-openssl-opt="$(sh packages/build/configure-args.sh --print-openssl-opt)" \
 && make -j"$(nproc)" \
 && make install DESTDIR=/out \
 && cp -a /tmp/deps-staging/. /out/

# Same post-install fixes as the packages: install the packaged tengine.conf,
# substitute the real libdir into lua_package_cpath.
RUN set -eux \
 && rm -f /out/etc/tengine/*.default \
 && install -p -m 0644 packages/build/conf/tengine.conf /out/etc/tengine/tengine.conf \
 && install -d -m 0755 /out/etc/tengine/conf.d \
 && install -p -m 0644 packages/build/conf/conf.d/default.conf /out/etc/tengine/conf.d/default.conf \
 && sed -i -e 's|@TENGINE_LIBDIR@|/usr/lib|g' /out/etc/tengine/tengine.conf

FROM ${RUNTIME_IMAGE}
ARG TENGINE_REPO
ARG TENGINE_REF
LABEL org.opencontainers.image.title="Tengine" \
      org.opencontainers.image.description="Tengine with Tongsuo (NTLS), xquic (QUIC/HTTP-3), Lua, headers-more, xslt, image_filter, geoip" \
      org.opencontainers.image.version="${TENGINE_REF}" \
      org.opencontainers.image.url="https://tengine.taobao.org/" \
      org.opencontainers.image.source="https://github.com/${TENGINE_REPO}" \
      org.opencontainers.image.licenses="BSD-2-Clause AND Apache-2.0 AND MIT"

# libstdc++ is needed by libxquic; libxslt / gd / geoip — runtime libraries
# of the corresponding dynamic modules.
RUN set -eux \
 && apk add --no-cache pcre2 zlib libstdc++ ca-certificates tzdata libxslt gd geoip \
 && addgroup -S tengine \
 && adduser -S -D -H -G tengine -s /sbin/nologin -h /var/cache/tengine \
        -g "Tengine web server" tengine

COPY --from=builder /out/ /

RUN set -eux \
 && install -d -m 0755 -o tengine -g tengine /var/log/tengine \
 && install -d -m 0700 -o tengine -g tengine /var/cache/tengine \
 && ln -sf /dev/stdout /var/log/tengine/access.log \
 && ln -sf /dev/stderr /var/log/tengine/error.log \
 && /usr/sbin/tengine -t

# 443/udp — that's QUIC / HTTP-3.
EXPOSE 80 443 443/udp

# SIGQUIT — graceful shutdown signal for Tengine.
STOPSIGNAL SIGQUIT

CMD ["/usr/sbin/tengine", "-g", "daemon off;"]
