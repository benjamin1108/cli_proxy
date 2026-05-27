# macOS system proxy -> shell proxy env
# Usage:
#   proxy_on
#   proxy_off
#   proxy_status

__cli_proxy_scutil_value() {
  local key="$1"
  scutil --proxy 2>/dev/null | awk -v key="$key" '$1 == key { print $3; exit }'
}

__cli_proxy_url_from_system() {
  local kind="$1"
  local scheme="$2"
  local enabled host port

  enabled="$(__cli_proxy_scutil_value "${kind}Enable")"
  [[ "$enabled" == "1" ]] || return 1

  host="$(__cli_proxy_scutil_value "${kind}Proxy")"
  port="$(__cli_proxy_scutil_value "${kind}Port")"
  [[ -n "$host" && -n "$port" ]] || return 1

  printf "%s://%s:%s\n" "$scheme" "$host" "$port"
}

proxy_on() {
  if ! command -v scutil >/dev/null 2>&1; then
    echo "proxy_on: scutil not found; this script is for macOS."
    return 1
  fi

  local http_url https_url socks_url
  http_url="$(__cli_proxy_url_from_system HTTP http || true)"
  https_url="$(__cli_proxy_url_from_system HTTPS http || true)"
  socks_url="$(__cli_proxy_url_from_system SOCKS socks5h || true)"

  unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY

  if [[ -z "$http_url" && -z "$https_url" && -z "$socks_url" ]]; then
    local pac_enabled autodiscovery_enabled
    pac_enabled="$(__cli_proxy_scutil_value ProxyAutoConfigEnable)"
    autodiscovery_enabled="$(__cli_proxy_scutil_value ProxyAutoDiscoveryEnable)"

    if [[ "$pac_enabled" == "1" || "$autodiscovery_enabled" == "1" ]]; then
      echo "proxy_on: system proxy uses PAC/autodiscovery; cannot safely convert it to fixed shell env."
    else
      echo "proxy_on: no static system proxy is enabled."
    fi
    return 1
  fi

  if [[ -n "$http_url" ]]; then
    export http_proxy="$http_url"
    export HTTP_PROXY="$http_url"
  fi

  if [[ -n "$https_url" ]]; then
    export https_proxy="$https_url"
    export HTTPS_PROXY="$https_url"
  elif [[ -n "$http_url" ]]; then
    export https_proxy="$http_url"
    export HTTPS_PROXY="$http_url"
  fi

  if [[ -n "$socks_url" ]]; then
    export all_proxy="$socks_url"
    export ALL_PROXY="$socks_url"

    if [[ -z "$http_url" && -z "$https_url" ]]; then
      export http_proxy="$socks_url"
      export HTTP_PROXY="$socks_url"
      export https_proxy="$socks_url"
      export HTTPS_PROXY="$socks_url"
    fi
  fi

  local proxy_no_proxy="${no_proxy:-${NO_PROXY:-localhost,127.0.0.1,::1,*.local}}"
  export no_proxy="$proxy_no_proxy"
  export NO_PROXY="$proxy_no_proxy"

  proxy_status
}

proxy_off() {
  unset http_proxy https_proxy all_proxy no_proxy
  unset HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY
  echo "Proxy off for current shell."
}

proxy_status() {
  echo "Current shell proxy:"
  echo "  http_proxy=${http_proxy:-<unset>}"
  echo "  https_proxy=${https_proxy:-<unset>}"
  echo "  all_proxy=${all_proxy:-<unset>}"
  echo "  no_proxy=${no_proxy:-<unset>}"
}
