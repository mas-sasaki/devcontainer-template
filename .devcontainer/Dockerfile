# syntax=docker/dockerfile:1
FROM --platform=amd64 mcr.microsoft.com/devcontainers/base:ubuntu-24.04

# Fix zsh theme for terminal line wrapping
# NOTE: build context is the repo root (see devcontainer.json "context": ".."),
# so .devcontainer-relative paths are prefixed with .devcontainer/
COPY --chown=vscode:vscode .devcontainer/devcontainers-fixed.zsh-theme /home/vscode/.oh-my-zsh/custom/themes/devcontainers.zsh-theme
RUN echo '\n# Fix terminal size for docker exec\nexport COLUMNS=$(tput cols 2>/dev/null || echo 80)\nexport LINES=$(tput lines 2>/dev/null || echo 24)' >> /home/vscode/.zshrc

RUN apt-get update -y \
    && apt-get install -y --no-install-recommends ca-certificates curl xz-utils

# Install Nix (Determinate Systems installer, container-friendly)
# https://github.com/DeterminateSystems/nix-installer
# NOTE: filter-syscalls = false is required because this container runs under
# amd64 emulation (--platform=amd64 on Apple Silicon); the seccomp BPF filter
# cannot be loaded under qemu ("unable to load seccomp BPF program").
# NOTE: devenv.cachix.org is intentionally NOT added here. devenv adds its own
# cache (substituter + trusted key) at runtime, and vscode is a trusted user so
# it takes effect. Adding it to the global nix config too causes devenv to warn
# "Substituter 'https://devenv.cachix.org' is already present ..." on every shell
# entry (direnv -> devenv). Letting devenv own it keeps a single source of truth.
RUN curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
    | sh -s -- install linux --no-confirm --init none \
      --extra-conf "trusted-users = root vscode" \
      --extra-conf "sandbox = false" \
      --extra-conf "filter-syscalls = false" \
      --extra-conf "http-connections = 128" \
      --extra-conf "max-substitution-jobs = 32"
ENV PATH="/nix/var/nix/profiles/default/bin:${PATH}"

# Multi-user Nix installed with --init none has no auto-started daemon, so each
# build step that talks to Nix must bring the daemon up first.
# Install devenv + direnv + starship.
# https://devenv.sh / https://direnv.net / https://starship.rs
RUN (pgrep -x nix-daemon >/dev/null || nohup nix-daemon >/tmp/nix-daemon.log 2>&1 &) \
    && sleep 3 \
    && nix profile install nixpkgs#devenv nixpkgs#direnv nixpkgs#starship

# Hook direnv + starship into the vscode user's shells so entering the workspace
# auto-loads devenv and shows the starship prompt. The vscode account's login
# shell is bash, so bash must be hooked too; zsh is hooked as well for interactive
# sessions. starship init must come AFTER direnv hook so its PROMPT wins; if
# starship fails to init the devcontainers-fixed zsh-theme's PROMPT is the fallback.
RUN echo 'eval "$(direnv hook zsh)"' >> /home/vscode/.zshrc \
    && echo 'eval "$(starship init zsh)"' >> /home/vscode/.zshrc \
    && echo 'eval "$(direnv hook bash)"' >> /home/vscode/.bashrc \
    && echo 'eval "$(starship init bash)"' >> /home/vscode/.bashrc

# Minimal starship config. Empty file = defaults. Placed under $HOME/.config so
# it survives on the (non-mounted) home dir baked into the image.
RUN mkdir -p /home/vscode/.config \
    && : > /home/vscode/.config/starship.toml \
    && chown -R vscode:vscode /home/vscode/.config

# Silence direnv's noisy "export +VAR ..." diff printed on every directory entry.
# NOTE: setting DIRENV_LOG_FORMAT="" does NOT work — direnv (2.37) treats an empty
# value as "use the default format", so it suppresses nothing. The mechanism that
# actually works is hide_env_diff in direnv.toml.
RUN mkdir -p /home/vscode/.config/direnv \
    && printf '[global]\nhide_env_diff = true\n' > /home/vscode/.config/direnv/direnv.toml \
    && chown -R vscode:vscode /home/vscode/.config/direnv

# Warm the /nix store at build time by pre-building the devenv environment.
# This bakes packages into the image so `--rm` container restarts stay fast.
# devenv.lock is generated on first build; the workspace copy is committed to git.
COPY --chown=vscode:vscode devenv.nix devenv.yaml /tmp/devenv-warm/
RUN (pgrep -x nix-daemon >/dev/null || nohup nix-daemon >/tmp/nix-daemon.log 2>&1 &) \
    && sleep 3 \
    && cd /tmp/devenv-warm && devenv build || true

USER vscode

ENV CLAUDE_CONFIG_DIR="/home/vscode/.claude"
ENV TZ="Asia/Tokyo"
ENV LANG="en_US.UTF-8"
