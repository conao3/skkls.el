<p align="center"><img src="docs/assets/banner.png" alt="skkls.el: Japanese SKK input for Emacs through a language server" width="880"></p>
<p align="center"><strong>Japanese SKK input for Emacs through a language server</strong></p>
<p align="center"><a href="https://elispore.conao3.com/?q=repo:conao3/skkls.el"><img src="https://img.shields.io/static/v1?label=elispore&message=skkls.el&color=c96442" alt="Elispore"></a> <a href="skkls.el"><img src="https://img.shields.io/badge/Emacs-29.1%2B-7F5AB6" alt="Emacs 29.1+"></a> <a href="https://github.com/conao3/skkls.el/stargazers"><img src="https://img.shields.io/github/stars/conao3/skkls.el?style=flat" alt="GitHub stars"></a></p>
<p align="center"><a href="#installation">Install</a> | <a href="#usage">Usage</a> | <a href="#license">License</a></p>
<h1>skkls.el</h1>

An Emacs client for SKK input servers that implement the LSP `inputKey` command.

## Requirements

- Emacs 29.1 or later
- An SKK language server that speaks LSP over standard I/O. The default executable is `skkls`.

## Installation

### Manual Installation

Clone this repository and add it to your load path:

```elisp
(add-to-list 'load-path "/path/to/skkls.el")
(require 'skkls)
```

### With leaf.el

```elisp
(leaf skkls
  :load-path "/path/to/skkls.el"
  :require t)
```

## Usage

Enable the minor mode with `M-x skkls-mode`. Type printable ASCII keys, including space, to send them to the server. The server determines how to convert input and select candidates. Each buffer starts its own session on the first printable key.

When point, buffer text, or narrowing changes between requests, the next key starts a fresh session. `C-g` discards the session and leaves the text already inserted in the buffer. Use `M-x skkls-reset-session` to discard the session without disabling the mode. Disabling the mode, changing major modes, or killing the buffer closes the session.

Set the command and its arguments with `M-x customize-option RET skkls-server-command`. For example:

```elisp
(setq skkls-server-command '("/path/to/skkls"))
```

If your server documents additional options, set `skkls-server-initialization-options` to pass them in the LSP initialize request. For example, a server that accepts a `profile` option can be configured with:

```elisp
(setq-local skkls-server-initialization-options '(:profile "personal"))
```

Use a plist or hash table for a JSON object, a vector for an array, or leave the option at `nil` to omit it. Both settings can be buffer-local. After changing either setting, run `M-x skkls-reset-session` to apply it on the next key.

The minor mode manages its connection independently of Eglot, so it can run alongside a programming-language server.

## Development

Run `make check` with Emacs and Python 3 installed. The tests use a local mock server to exercise the JSON-RPC connection and buffer edits.

## License

GPL-3.0-or-later

## Author

Naoya Yamashita ([@conao3](https://github.com/conao3))
