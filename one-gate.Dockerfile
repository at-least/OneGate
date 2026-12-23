# What OneGate's own whole gate runs in: Debian 13 with Swift, and what its tests start.
FROM swift:6.4.3-trixie
RUN apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -qy --no-install-recommends \
    ca-certificates curl jq make openjdk-21-jdk-headless openssh-client procps python3 rsync strace unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
# not Debian's: its node takes no type out of TypeScript, and it has no package of uv
RUN set -eu; \
    get() { curl -fsSL "$1" -o /tmp/got; echo "$2  /tmp/got" | sha256sum --check --quiet; }; \
    get https://nodejs.org/dist/v26.13.0/node-v26.13.0-linux-x64.tar.xz \
      d28a96af6c38596f6d9d97c0ee531c13d238d757742387d1928de822d959e997; \
    tar -xJf /tmp/got -C /usr/local --strip-components 1 --exclude='*/*.md' --exclude='*/LICENSE'; \
    get https://github.com/astral-sh/uv/releases/download/0.11.21/uv-x86_64-unknown-linux-gnu.tar.gz \
      8c88519b0ef0af9801fcdee419bbb12116bd9e6b18e162ae093c932d8b264050; \
    tar -xzf /tmp/got -C /usr/local/bin --strip-components 1; \
    rm /tmp/got
