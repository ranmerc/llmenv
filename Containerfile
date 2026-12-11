FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash build-essential ca-certificates curl fd-find git git-lfs jq less \
      openssh-client procps python3 ripgrep sudo tmux unzip \
 && rm -rf /var/lib/apt/lists/*

# gh — official GitHub CLI apt repository
RUN mkdir -p /etc/apt/keyrings \
 && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      -o /etc/apt/keyrings/githubcli-archive-keyring.gpg \
 && chmod 0644 /etc/apt/keyrings/githubcli-archive-keyring.gpg \
 && echo "deb [arch=arm64 signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends gh \
 && rm -rf /var/lib/apt/lists/*

# omp — pinned, checksummed; lives in the image, never the host's brew binary
ARG OMP_VERSION=19.4.10
ARG OMP_SHA256=87facb00affa126b7e357272223ad080c835178f7ecdcd5bdd992b379d115bf2
RUN curl -fsSL -o /usr/local/bin/omp \
      "https://github.com/can1357/oh-my-pi/releases/download/v${OMP_VERSION}/omp-linux-arm64" \
 && echo "${OMP_SHA256}  /usr/local/bin/omp" | sha256sum -c - \
 && chmod 0555 /usr/local/bin/omp

RUN ln -s /usr/bin/fdfind /usr/local/bin/fd

# Secrets are injected by llmenv into /run/secrets/env (tmpfs) at every up, never
# through argv. Login shells pick them up here.
RUN printf '%s\n' \
      '# llmenv: load injected secrets if present' \
      'if [ -r /run/secrets/env ]; then' \
      '    set -a' \
      '    . /run/secrets/env' \
      '    set +a' \
      'fi' > /etc/profile.d/llmenv.sh \
 && chmod 0644 /etc/profile.d/llmenv.sh

# uid/gid match the macOS host user so bind-mounted files keep sane ownership.
# -o allows reusing a gid that already exists in Debian (e.g. 20 = dialout).
ARG AGENT_UID=501
ARG AGENT_GID=20
RUN groupadd -o -g "$AGENT_GID" agent 2>/dev/null || true \
 && useradd -u "$AGENT_UID" -g "$AGENT_GID" -m -s /bin/bash agent \
 && echo 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent \
 && chmod 0440 /etc/sudoers.d/agent

USER agent
WORKDIR /home/agent
CMD ["sleep", "infinity"]
