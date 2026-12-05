#!/usr/bin/env bash
# PostToolUse hook: format Elixir files right after the agent edits them,
# so diffs stay clean and `mix precommit` never fails on formatting.
set -euo pipefail

file=$(grep -oE '"file_path"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed -E 's/.*"([^"]*)"$/\1/')

case "$file" in
  *.ex | *.exs | *.heex) ;;
  *) exit 0 ;;
esac

if ! command -v mix >/dev/null 2>&1; then
  for dir in "$HOME"/.elixir-install/installs/elixir/*/bin; do PATH="$dir:$PATH"; done
  for dir in "$HOME"/.elixir-install/installs/otp/*/bin; do PATH="$dir:$PATH"; done
fi

cd "${CLAUDE_PROJECT_DIR:-.}"
mix format "$file" 2>&1 || {
  echo "mix format failed for $file" >&2
  exit 2
}
