FROM node:24

ARG TZ
ENV TZ="$TZ"

# Install basic development tools and iptables/ipset
RUN apt-get update && apt-get install -y --no-install-recommends \
  less \
  git \
  procps \
  sudo \
  fzf \
  zsh \
  man-db \
  unzip \
  gnupg2 \
  gh \
  iptables \
  ipset \
  iproute2 \
  dnsutils \
  aggregate \
  jq \
  nano \
  vim \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

# Ensure default node user has access to /usr/local/share
RUN mkdir -p /usr/local/share/npm-global && \
  chown -R node:node /usr/local/share

ARG USERNAME=node

# Shell history folder (a volume is mounted here; zsh writes to it, see the zsh setup below)
RUN mkdir /commandhistory && chown -R $USERNAME /commandhistory

# Set `DEVCONTAINER` environment variable to help with orientation
ENV DEVCONTAINER=true

# Create workspace and config directories and set permissions
RUN mkdir -p /workspace /home/node/.claude && \
  chown -R node:node /workspace /home/node/.claude

WORKDIR /workspace

ARG GIT_DELTA_VERSION=0.18.2
RUN ARCH=$(dpkg --print-architecture) && \
  wget "https://github.com/dandavison/delta/releases/download/${GIT_DELTA_VERSION}/git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
  sudo dpkg -i "git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
  rm "git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb"

# Set up non-root user
USER node

# Install global packages
ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH=$PATH:/usr/local/share/npm-global/bin

# Set the default shell to zsh rather than sh
ENV SHELL=/bin/zsh

# Set the default editor and visual
ENV EDITOR=vim
ENV VISUAL=vim

# Default powerline10k theme
ARG ZSH_IN_DOCKER_VERSION=1.2.0
RUN sh -c "$(wget -O- https://github.com/deluan/zsh-in-docker/releases/download/v${ZSH_IN_DOCKER_VERSION}/zsh-in-docker.sh)" -- \
  -p git \
  -p fzf \
  -a "source /usr/share/doc/fzf/examples/key-bindings.zsh" \
  -a "source /usr/share/doc/fzf/examples/completion.zsh" \
  -a "export HISTFILE=/commandhistory/.zsh_history" \
  -a "setopt INC_APPEND_HISTORY" \
  -x

# Playwright MCP + matching headless Chromium, installed at build time
# (the firewall blocks browser downloads at runtime)
RUN npm install -g @playwright/mcp@latest

# System libraries Chromium needs (apt, so root)
USER root
RUN node "$(npm root -g)/@playwright/mcp/node_modules/playwright/cli.js" install-deps chromium
USER node

# The browser itself, using the MCP's own bundled Playwright so the versions match
RUN node "$(npm root -g)/@playwright/mcp/node_modules/playwright/cli.js" install chromium

# --- toolchains ---
USER root

# C/C++ (bookworm: cmake 3.25)
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake ninja-build gdb valgrind \
      clang clangd clang-format clang-tidy locales \
  && sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen && locale-gen \
  && rm -rf /var/lib/apt/lists/*

# Go
ARG GO_VERSION=1.25.5
ARG TARGETARCH
RUN curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${TARGETARCH}.tar.gz" | tar -xz -C /usr/local
ENV PATH=$PATH:/usr/local/go/bin:/home/node/go/bin \
    GOTOOLCHAIN=local

USER node

# Claude Code, after the heavy layers: `sandbox update` changes CLAUDE_BUST,
# which reinstalls Claude without re-running anything above
ARG CLAUDE_CODE_VERSION=latest
ARG CLAUDE_BUST=0
RUN echo "claude bust: $CLAUDE_BUST" && npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}

# --- Small files last: editing them rebuilds in seconds ---

# Firewall script, runnable via sudo (the only thing node may sudo)
COPY init-firewall.sh /usr/local/bin/
USER root
RUN chmod +x /usr/local/bin/init-firewall.sh && \
  echo "node ALL=(root) NOPASSWD: /usr/local/bin/init-firewall.sh" > /etc/sudoers.d/node-firewall && \
  chmod 0440 /etc/sudoers.d/node-firewall
USER node

# Statusline (the entrypoint points Claude at it)
COPY --chmod=755 statusline.sh /usr/local/bin/claude-statusline

# Launch the network entry point / firewalls
COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sleep", "infinity"]
