# 🗂 dotfiles

My dotfiles for productive work.

[![Mirror][mirror.icon]][mirror.page]

## 🧩 Installation

```bash
$ bash -c "$(curl -fsSL https://raw.githubusercontent.com/kamilsk/dotfiles/HEAD/install)"
$ curl -sSfL https://install.octolab.org/dotfiles | bash
```

When you have it, just use `$ self-update` to sync it with the remote.

To proxy the Homebrew step, export `PROXY_SOCKS5` as a `socks5h://host:port` URL in `~/.zshenv` and run `self-update --proxy all`.

## 📰 Articles

- [Advanced Bash-Scripting Guide](https://tldp.org/LDP/abs/html/index.html).
- [Managing commit signature verification](https://docs.github.com/en/authentication/managing-commit-signature-verification).

## 💻 Environment

- [brew.sh](https://brew.sh)
- [docker](https://www.docker.com)
- [vim](https://www.vim.org)
- [zsh](https://www.zsh.org)

## macOS settings

[Capture selected macOS preferences](config/macos/README.md) per host as `config/macos/<host>.json`,
with a CUE schema and source mapping in `settings.cue`. The guide explains the
collection model, current coverage, blind spots, and the expansion plan toward
declarative configuration.

<p align="right">made with ❤️ for everyone by <a href="https://www.octolab.org/">OctoLab</a></p>

[mirror.page]:      https://bitbucket.org/kamilsk/dotfiles
[mirror.icon]:      https://img.shields.io/badge/mirror-bitbucket-blue
