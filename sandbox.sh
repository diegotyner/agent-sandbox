#!/usr/bin/env bash
# sandbox: run the current project inside the agent-sandbox container.
# Usage: sandbox [shell|claude|up|stop|down|logs|build|update|name]   (no argument = shell)
set -euo pipefail

SANDBOX_HOME="$(dirname "$(readlink -f "$0")")"

# Project = the git repo you're in (or the current folder outside one)
here="$(pwd -P)"
root="$(git -C "$here" rev-parse --show-toplevel 2>/dev/null || echo "$here")"
case "$root" in
  "$HOME"|/) echo "sandbox: refusing to mount $root (run it inside a project)" >&2; exit 1 ;;
esac

export SANDBOX_PROJECT_DIR="$root"                          # compose mounts this at /workspace
name="sb-$(printf %s "$root" | sha1sum | cut -c1-12)"       # per-project container + volumes
workdir="/workspace${here#"$root"}"                         # open in the same subfolder you're in

dc() { docker compose -p "$name" -f "$SANDBOX_HOME/compose.yaml" "$@"; }
running() { [ -n "$(dc ps -q --status running dev 2>/dev/null)" ]; }
start() {
  docker image inspect agent-sandbox >/dev/null 2>&1 || dc build   # never let compose try a pull
  dc up -d --wait || {
    echo "sandbox: container didn't become ready; last log lines:" >&2
    dc logs --tail 30 dev >&2
    exit 1
  }
}
ensure_up() { running || start; }

cmd="${1:-shell}"; shift || true
case "$cmd" in
  shell)  ensure_up; dc exec -w "$workdir" dev zsh ;;
  claude) ensure_up; dc exec -w "$workdir" dev claude "$@" ;;
  up)     start ;;                       # also switches a running container to a newer image
  stop)   dc stop ;;
  down)   dc down ;;                     # removes the container; volumes (login, history) stay
  logs)   dc logs "$@" dev ;;
  build)  dc build "$@" && echo "built: run 'sandbox up' in a project to switch it to the new image" ;;
  update) dc build --build-arg CLAUDE_BUST="$(date +%s)" && echo "updated: run 'sandbox up' in a project to switch it" ;;
  name)   echo "$name  ->  $root" ;;
  *)      echo "usage: sandbox [shell|claude|up|stop|down|logs|build|update|name]" >&2; exit 1 ;;
esac
