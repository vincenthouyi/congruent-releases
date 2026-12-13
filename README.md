# Congruent downloads

[Download Congruent](https://github.com/vincenthouyi/congruent-releases/releases).
Archives are available for Linux x86-64, Linux ARM64, and macOS on Apple silicon.

## Install

The installer requires `curl`, `jq`, and `tar`.

```sh
curl -fsSL https://raw.githubusercontent.com/vincenthouyi/congruent-releases/main/install.sh | sh
```

The installer uses the stable channel, installs `congruent-server` into
`~/.local/bin`, and registers the user service. Pass options after `sh -s --`:

| Option | Meaning |
| --- | --- |
| `--channel nightly\|beta\|stable` | Select the release channel |
| `--dir <path>` | Set the installation directory |
| `--no-service` | Install the binary only, or remove it without touching the service |
| `--uninstall` | Unregister the user service and remove the binary; data in `~/.congruent` is kept |

`nightly.json`, `beta.json`, and `stable.json` identify the current release of
each channel. Every channel is built from source with its own version:
`0.4.0-nightly.20261212` (a second build that day is `0.4.0-nightly.20261212.2`),
`0.4.0-beta.3`, and `0.4.0`, tagged with a `v` prefix. Nightly ships Linux
archives; beta and stable also ship macOS. Each manifest lists the archive URL
and SHA256 by platform, and the installer verifies the downloaded archive
before installing it. Use `sh tests/install_test.sh` to test installation
against local fixtures.
