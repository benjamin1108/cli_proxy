# cli_proxy

`cli_proxy` reads the current macOS system proxy settings and exposes them as
shell proxy environment variables for the current zsh session.

## One-line Install

```sh
curl -fsSL -H 'Accept: application/vnd.github.raw' 'https://api.github.com/repos/benjamin1108/cli_proxy/contents/install.sh?ref=main' | zsh
```

Then reload zsh config and enable proxy env in the current shell:

```sh
source ~/.zshrc
proxy_on
```

## Commands

```sh
proxy_on
proxy_off
proxy_status
```

- `proxy_on`: reads `scutil --proxy`, finds enabled static HTTP, HTTPS, and
  SOCKS proxy settings, and exports `http_proxy`, `https_proxy`, `all_proxy`,
  plus uppercase variants.
- `proxy_off`: unsets those proxy environment variables in the current shell.
- `proxy_status`: prints the current shell proxy environment variables.

`proxy_off` does not change macOS system proxy settings. It only unsets command
line proxy variables for the current shell.

## What Gets Installed

The installer downloads `proxy.zsh` to:

```sh
${XDG_CONFIG_HOME:-$HOME/.config}/cli_proxy/proxy.zsh
```

It injects one managed block into `~/.zshrc`:

```sh
# >>> cli_proxy >>>
[[ -r /path/to/proxy.zsh ]] && source /path/to/proxy.zsh
# <<< cli_proxy <<<
```

The installer is idempotent. Running it again updates the installed helper file
and replaces the existing managed block instead of appending duplicates.

## PAC Limitation

If macOS is configured with PAC or proxy autodiscovery only, `proxy_on` refuses
to guess a fixed proxy URL because the current destination can affect the proxy
choice.

## Development

Run the test suite:

```sh
zsh tests/run.zsh
```
