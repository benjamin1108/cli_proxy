#!/usr/bin/env zsh
set -e
set -u
set -o pipefail

CLI_PROXY_REPO="${CLI_PROXY_REPO:-benjamin1108/cli_proxy}"
CLI_PROXY_BRANCH="${CLI_PROXY_BRANCH:-main}"
CLI_PROXY_API_BASE="${CLI_PROXY_API_BASE:-https://api.github.com/repos/${CLI_PROXY_REPO}/contents}"
CLI_PROXY_INSTALL_DIR="${CLI_PROXY_INSTALL_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/cli_proxy}"
CLI_PROXY_ZSHRC="${CLI_PROXY_ZSHRC:-$HOME/.zshrc}"

CLI_PROXY_MARKER_BEGIN="# >>> cli_proxy >>>"
CLI_PROXY_MARKER_END="# <<< cli_proxy <<<"
CLI_PROXY_TARGET="$CLI_PROXY_INSTALL_DIR/proxy.zsh"

__cli_proxy_need_command() {
  local name="$1"
  if ! command -v "$name" >/dev/null 2>&1; then
    echo "install.sh: required command not found: $name" >&2
    return 1
  fi
}

__cli_proxy_fetch_proxy_zsh() {
  local target="$1"

  if [[ -n "${CLI_PROXY_SOURCE_DIR:-}" ]]; then
    cp "$CLI_PROXY_SOURCE_DIR/proxy.zsh" "$target"
    return
  fi

  __cli_proxy_need_command curl
  if [[ -n "${CLI_PROXY_RAW_BASE:-}" ]]; then
    curl -fsSL "$CLI_PROXY_RAW_BASE/proxy.zsh" -o "$target"
  else
    curl -fsSL \
      -H "Accept: application/vnd.github.raw" \
      "${CLI_PROXY_API_BASE}/proxy.zsh?ref=${CLI_PROXY_BRANCH}" \
      -o "$target"
  fi
}

__cli_proxy_quote_zsh_path() {
  local file_path="$1"
  printf "%q" "$file_path"
}

__cli_proxy_strip_managed_block() {
  local input="$1"
  local output="$2"

  awk \
    -v begin="$CLI_PROXY_MARKER_BEGIN" \
    -v end="$CLI_PROXY_MARKER_END" \
    '
      $0 == begin { skip = 1; next }
      $0 == end { skip = 0; next }
      skip != 1 { print }
    ' "$input" > "$output"
}

__cli_proxy_validate_zshrc_markers() {
  local begin_count end_count

  begin_count="$(grep -Fc -- "$CLI_PROXY_MARKER_BEGIN" "$CLI_PROXY_ZSHRC" || true)"
  end_count="$(grep -Fc -- "$CLI_PROXY_MARKER_END" "$CLI_PROXY_ZSHRC" || true)"

  if [[ "$begin_count" != "$end_count" ]]; then
    echo "install.sh: mismatched cli_proxy markers in $CLI_PROXY_ZSHRC" >&2
    echo "install.sh: remove or fix the managed block before reinstalling." >&2
    return 1
  fi
}

__cli_proxy_install_proxy_file() {
  local tmp_file

  mkdir -p "$CLI_PROXY_INSTALL_DIR"
  tmp_file="$(mktemp "${TMPDIR:-/tmp}/cli_proxy_proxy.zsh.XXXXXX")"
  __cli_proxy_fetch_proxy_zsh "$tmp_file"
  chmod 0644 "$tmp_file"
  mv "$tmp_file" "$CLI_PROXY_TARGET"
}

__cli_proxy_install_zshrc_block() {
  local zshrc_dir tmp_zshrc quoted_target

  zshrc_dir="${CLI_PROXY_ZSHRC:h}"
  mkdir -p "$zshrc_dir"
  touch "$CLI_PROXY_ZSHRC"
  __cli_proxy_validate_zshrc_markers

  tmp_zshrc="$(mktemp "${TMPDIR:-/tmp}/cli_proxy_zshrc.XXXXXX")"
  __cli_proxy_strip_managed_block "$CLI_PROXY_ZSHRC" "$tmp_zshrc"

  quoted_target="$(__cli_proxy_quote_zsh_path "$CLI_PROXY_TARGET")"

  {
    if [[ -s "$tmp_zshrc" ]]; then
      tail -n 1 "$tmp_zshrc" | grep -q '^$' || echo
    fi
    echo "$CLI_PROXY_MARKER_BEGIN"
    echo "# Source macOS system-proxy helpers for the current shell."
    echo "[[ -r $quoted_target ]] && source $quoted_target"
    echo "$CLI_PROXY_MARKER_END"
  } >> "$tmp_zshrc"

  mv "$tmp_zshrc" "$CLI_PROXY_ZSHRC"
}

main() {
  __cli_proxy_need_command awk
  __cli_proxy_install_proxy_file
  __cli_proxy_install_zshrc_block

  echo "cli_proxy installed."
  echo "  helper: $CLI_PROXY_TARGET"
  echo "  zshrc:  $CLI_PROXY_ZSHRC"
  echo
  echo "Run now:"
  echo "  source \"$CLI_PROXY_ZSHRC\""
  echo "  proxy_on"
  echo
  echo "Commands:"
  echo "  proxy_on      enable shell proxy env from macOS system proxy"
  echo "  proxy_off     unset shell proxy env in current shell"
  echo "  proxy_status  show current shell proxy env"
}

main "$@"
