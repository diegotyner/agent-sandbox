#!/bin/sh
set -e
rm -f /tmp/sandbox-ready
sudo /usr/local/bin/init-firewall.sh   # always runs, whatever the command

# # --- Per-project Claude config. Each project has its own volume, so set these up on first start. ---
SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"

# Statusline: add it only if missing, so a per-project change sticks
[ -s "$SETTINGS" ] || echo '{}' > "$SETTINGS"
if ! jq -e '.statusLine' "$SETTINGS" >/dev/null 2>&1; then
  tmp=$(mktemp)
  jq '.statusLine = {"type":"command","command":"/usr/local/bin/claude-statusline"}' "$SETTINGS" > "$tmp" \
    && mv "$tmp" "$SETTINGS" || { rm -f "$tmp"; echo "entrypoint: couldn't add statusline" >&2; }
fi

# Playwright MCP: same arguments Real Finder used; skipped if already registered
claude mcp get playwright >/dev/null 2>&1 || \
  claude mcp add --scope user playwright -- playwright-mcp --headless --isolated --browser chromium >/dev/null 2>&1 || \
  echo "entrypoint: couldn't add Playwright MCP" >&2

touch /tmp/sandbox-ready
exec "$@"                              # then become the requested process
