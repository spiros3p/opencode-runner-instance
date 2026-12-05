# syntax=docker/dockerfile:1
# Headless opencode runner. Native opencode HTTP server + flat repo helper.
# Optional browser VS Code (off by default). No second harness, no web-search
# stack.
FROM node:26-bookworm-slim

ENV LANG=C.UTF-8 TZ=Europe/Athens \
     ENABLE_CODE_SERVER=false \
     GH_NO_UPDATE_NOTIFIER=1

RUN apt-get update \
     && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
     ca-certificates nano curl git openssh-client python3 sudo supervisor util-linux \
     && rm -rf /var/lib/apt/lists/*

RUN userdel -r node 2>/dev/null; groupdel node 2>/dev/null; \
     useradd --create-home --uid 1000 --user-group --shell /bin/bash agent \
     && mkdir -p /run/supervisor /workspace \
     && chown agent:agent /run/supervisor /workspace \
     && echo 'agent ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/agent \
     && chmod 440 /etc/sudoers.d/agent

# V2 CLI lives in @opencode/cli. The legacy `opencode-ai` npm package stops at
# 1.19.6 and cannot reach the Go provider API (stable x-opencode-session header).
ARG OPENCODE_VERSION=2.4.5
RUN npm install -g --no-fund --no-audit "@opencode/cli@${OPENCODE_VERSION}" \
     && opencode --version

# code-server stays in the image; ENABLE_CODE_SERVER decides if it runs.
# Digests copied from GitHub release asset metadata for v4.145.0.
ARG CODE_SERVER_VERSION=4.146.0
ARG CS_SHA_AMD64=cf7e82ca5fe1df664d43a43d900c3c9710f8f3403a5e8d0e18f6a12d10d7401b
ARG CS_SHA_ARM64=3df88f7f1feecce3583ab0109c5f6bf14f90ae3a44939b4257ccd9850ef37a6e
RUN CS_ARCH="$(uname -m | sed 's/x86_64/amd64/; s/aarch64/arm64/')" \
     && case "$CS_ARCH" in \
          amd64) CS_SHA="$CS_SHA_AMD64" ;; \
          arm64) CS_SHA="$CS_SHA_ARM64" ;; \
          *) echo "unsupported arch: $CS_ARCH" >&2; exit 1 ;; \
        esac \
     && curl -fsSL "https://github.com/coder/code-server/releases/download/v${CODE_SERVER_VERSION}/code-server-${CODE_SERVER_VERSION}-linux-${CS_ARCH}.tar.gz" \
     -o /tmp/cs.tgz \
     && echo "$CS_SHA  /tmp/cs.tgz" | sha256sum -c - \
     && mkdir -p /usr/local/lib/code-server \
     && tar -xzf /tmp/cs.tgz -C /usr/local/lib/code-server --strip-components=1 \
     && ln -sfn /usr/local/lib/code-server/bin/code-server /usr/local/bin/code-server \
     && rm -f /tmp/cs.tgz

# GitHub CLI, for gh commands inside the container. Pinned version, digests
# from the release checksums file for v2.105.0. gh reads GH_TOKEN, which the
# entrypoint exports from FETCH_GITHUB_TOKEN.
ARG GH_VERSION=2.106.1
ARG GH_SHA_AMD64=1bbab1a7006c882dcfb729ea48dd592958b0a681b38da26692018f941955266d
ARG GH_SHA_ARM64=b661012cb007e5bb27ddc95946c1a4280d266f93af0c99cae7765c38fd78a97e0
RUN GH_ARCH="$(uname -m | sed 's/x86_64/amd64/; s/aarch64/arm64/')" \
     && case "$GH_ARCH" in \
          amd64) GH_SHA="$GH_SHA_AMD64" ;; \
          arm64) GH_SHA="$GH_SHA_ARM64" ;; \
          *) echo "unsupported arch: $GH_ARCH" >&2; exit 1 ;; \
        esac \
     && curl -fsSL "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_${GH_ARCH}.tar.gz" \
     -o /tmp/gh.tgz \
     && echo "$GH_SHA  /tmp/gh.tgz" | sha256sum -c - \
     && mkdir -p /usr/local/lib/gh \
     && tar -xzf /tmp/gh.tgz -C /usr/local/lib/gh --strip-components=1 \
     && ln -sfn /usr/local/lib/gh/bin/gh /usr/local/bin/gh \
     && gh --version \
     && rm -f /tmp/gh.tgz

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY scripts/fetch-repo /usr/local/bin/fetch-repo
COPY scripts/git-askpass /usr/local/bin/git-askpass
COPY scripts/opencode-config /usr/local/bin/opencode-config
COPY scripts/model-key-check /usr/local/bin/model-key-check
COPY scripts/opencode-gateway /usr/local/bin/opencode-gateway
COPY config/supervisord.conf /etc/supervisor/supervisord.conf
RUN chmod 755 /usr/local/bin/entrypoint.sh /usr/local/bin/fetch-repo \
      /usr/local/bin/git-askpass /usr/local/bin/opencode-config \
      /usr/local/bin/model-key-check \
      /usr/local/bin/opencode-gateway

EXPOSE 4096 8443
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
