#!/usr/bin/env zsh
set -u
set -o pipefail

ROOT="${0:A:h:h}"
TEST_ROOT="${TMPDIR:-/tmp}/cli_proxy_tests.$$"

mkdir -p "$TEST_ROOT"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  print -u2 -- "not ok - $1"
  exit 1
}

pass() {
  print -- "ok - $1"
}

assert_file_exists() {
  local file_path="$1"
  [[ -f "$file_path" ]] || fail "expected file to exist: $file_path"
}

assert_contains() {
  local file_path="$1"
  local expected="$2"
  grep -Fq -- "$expected" "$file_path" || fail "expected $file_path to contain: $expected"
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  [[ "$actual" == "$expected" ]] || fail "$label: expected '$expected', got '$actual'"
}

make_fake_scutil() {
  local dir="$1"
  local mode="$2"

  mkdir -p "$dir"
  cat > "$dir/scutil" <<'EOF'
#!/usr/bin/env zsh
if [[ "${1:-}" != "--proxy" ]]; then
  exit 64
fi

case "${CLI_PROXY_FAKE_SCUTIL_MODE:-static}" in
  static)
    cat <<'OUT'
<dictionary> {
  HTTPEnable : 1
  HTTPProxy : 127.0.0.1
  HTTPPort : 7890
  HTTPSEnable : 1
  HTTPSProxy : 127.0.0.1
  HTTPSPort : 7891
  SOCKSEnable : 1
  SOCKSProxy : 127.0.0.1
  SOCKSPort : 7892
}
OUT
    ;;
  http_only)
    cat <<'OUT'
<dictionary> {
  HTTPEnable : 1
  HTTPProxy : 10.0.0.2
  HTTPPort : 8080
  HTTPSEnable : 0
  SOCKSEnable : 0
}
OUT
    ;;
  pac)
    cat <<'OUT'
<dictionary> {
  HTTPEnable : 0
  HTTPSEnable : 0
  SOCKSEnable : 0
  ProxyAutoConfigEnable : 1
  ProxyAutoDiscoveryEnable : 0
}
OUT
    ;;
esac
EOF
  chmod +x "$dir/scutil"
}

test_install_injects_zshrc_idempotently() {
  local home="$TEST_ROOT/home-install"
  local out="$TEST_ROOT/install.out"
  local zshrc="$home/.zshrc"
  local installed="$home/.config/cli_proxy/proxy.zsh"

  mkdir -p "$home"
  print -- "# existing config" > "$zshrc"

  CLI_PROXY_SOURCE_DIR="$ROOT" \
    CLI_PROXY_ZSHRC="$zshrc" \
    XDG_CONFIG_HOME="$home/.config" \
    HOME="$home" \
    zsh "$ROOT/install.sh" > "$out"

  assert_file_exists "$installed"
  assert_contains "$zshrc" "# existing config"
  assert_contains "$zshrc" "# >>> cli_proxy >>>"
  assert_contains "$zshrc" "source"
  assert_contains "$zshrc" "$installed"

  CLI_PROXY_SOURCE_DIR="$ROOT" \
    CLI_PROXY_ZSHRC="$zshrc" \
    XDG_CONFIG_HOME="$home/.config" \
    HOME="$home" \
    zsh "$ROOT/install.sh" >> "$out"

  local marker_count
  marker_count="$(grep -Fc -- "# >>> cli_proxy >>>" "$zshrc")"
  assert_eq "1" "$marker_count" "installer should keep one managed block"
}

test_install_refuses_mismatched_zshrc_markers() {
  local home="$TEST_ROOT/home-broken-markers"
  local out="$TEST_ROOT/broken-markers.out"
  local zshrc="$home/.zshrc"
  local before="$TEST_ROOT/broken-markers.before"
  local exit_code

  mkdir -p "$home"
  {
    print -- "# before"
    print -- "# >>> cli_proxy >>>"
    print -- "broken managed block"
    print -- "# user config that must stay"
  } > "$zshrc"
  cp "$zshrc" "$before"

  CLI_PROXY_SOURCE_DIR="$ROOT" \
    CLI_PROXY_ZSHRC="$zshrc" \
    XDG_CONFIG_HOME="$home/.config" \
    HOME="$home" \
    zsh "$ROOT/install.sh" > "$out" 2>&1
  exit_code="$?"

  [[ "$exit_code" -ne 0 ]] || fail "installer should fail on mismatched markers"
  cmp -s "$before" "$zshrc" || fail "installer should preserve zshrc when markers are mismatched"
  grep -Fq -- "mismatched cli_proxy markers" "$out" || fail "installer should explain mismatched markers"
}

test_proxy_on_reads_static_system_proxy() {
  local fakebin="$TEST_ROOT/fakebin-static"
  make_fake_scutil "$fakebin" static

  CLI_PROXY_FAKE_SCUTIL_MODE=static PATH="$fakebin:$PATH" zsh -c '
    source "$1"
    proxy_on >/dev/null
    [[ "$http_proxy" == "http://127.0.0.1:7890" ]] || exit 11
    [[ "$HTTP_PROXY" == "$http_proxy" ]] || exit 12
    [[ "$https_proxy" == "http://127.0.0.1:7891" ]] || exit 13
    [[ "$HTTPS_PROXY" == "$https_proxy" ]] || exit 14
    [[ "$all_proxy" == "socks5h://127.0.0.1:7892" ]] || exit 15
    [[ "$ALL_PROXY" == "$all_proxy" ]] || exit 16
    [[ "$no_proxy" == "localhost,127.0.0.1,::1,*.local" ]] || exit 17
    [[ "$NO_PROXY" == "$no_proxy" ]] || exit 18
    proxy_off >/dev/null
    [[ -z "${http_proxy-}" && -z "${HTTP_PROXY-}" && -z "${all_proxy-}" && -z "${NO_PROXY-}" ]] || exit 19
  ' -- "$ROOT/proxy.zsh" || fail "proxy_on should export static proxy env"
}

test_proxy_on_uses_http_for_https_when_https_proxy_is_absent() {
  local fakebin="$TEST_ROOT/fakebin-http-only"
  make_fake_scutil "$fakebin" http_only

  CLI_PROXY_FAKE_SCUTIL_MODE=http_only PATH="$fakebin:$PATH" zsh -c '
    source "$1"
    proxy_on >/dev/null
    [[ "$http_proxy" == "http://10.0.0.2:8080" ]] || exit 21
    [[ "$https_proxy" == "$http_proxy" ]] || exit 22
    [[ -z "${all_proxy-}" ]] || exit 23
  ' -- "$ROOT/proxy.zsh" || fail "proxy_on should reuse HTTP proxy for HTTPS env"
}

test_proxy_on_refuses_pac_only_proxy() {
  local fakebin="$TEST_ROOT/fakebin-pac"
  local output exit_code
  make_fake_scutil "$fakebin" pac

  output="$(CLI_PROXY_FAKE_SCUTIL_MODE=pac PATH="$fakebin:$PATH" zsh -c 'source "$1"; proxy_on' -- "$ROOT/proxy.zsh" 2>&1)"
  exit_code="$?"

  [[ "$exit_code" -ne 0 ]] || fail "proxy_on should fail for PAC-only proxy"
  [[ "$output" == *"PAC/autodiscovery"* ]] || fail "proxy_on should explain PAC/autodiscovery limitation"
}

tests=(
  test_install_injects_zshrc_idempotently
  test_install_refuses_mismatched_zshrc_markers
  test_proxy_on_reads_static_system_proxy
  test_proxy_on_uses_http_for_https_when_https_proxy_is_absent
  test_proxy_on_refuses_pac_only_proxy
)

for test_name in "${tests[@]}"; do
  "$test_name"
  pass "$test_name"
done

print -- "All tests passed."
