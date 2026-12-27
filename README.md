<p align="center"><img src="docs/assets/banner.png" alt="skkls.el: Japanese SKK input for Emacs through a language server" width="880"></p>

<p align="center"><strong>Japanese SKK input for Emacs through a language server</strong></p>

<p align="center"><a href="https://elispore.conao3.com/?q=repo:conao3/skkls.el"><img src="https://img.shields.io/static/v1?label=elispore&message=skkls.el&color=c96442" alt="Elispore"></a> <a href="skkls.el"><img src="https://img.shields.io/badge/Emacs-29.1%2B-7F5AB6" alt="Emacs 29.1+"></a> <a href="https://github.com/conao3/skkls.el/stargazers"><img src="https://img.shields.io/github/stars/conao3/skkls.el?style=flat" alt="GitHub stars"></a></p>

<p align="center"><a href="#quick-start">Quick Start</a> | <a href="#example">Example</a> | <a href="#how-it-works">How It Works</a> | <a href="#license">License</a></p>

<h1>skkls.el</h1>

Maintaining a full SKK conversion engine inside Emacs Lisp duplicates dictionary loading and conversion logic across editors. `skkls.el` connects Emacs 29.1+ directly to any SKK language server that implements the LSP `inputKey` command over stdio JSON-RPC.

## Quick Start

Requires Emacs 29.1+ and an SKK language server speaking LSP over stdio on your `PATH` (default executable: `skkls`).

Add a local checkout to `load-path`:

```elisp
(add-to-list 'load-path "/path/to/skkls.el")
(require 'skkls)
```

Or with `leaf`:

```elisp
(leaf skkls
  :load-path "/path/to/skkls.el"
  :require t)
```

## Example

Enable the minor mode in any editing buffer:

```elisp
M-x skkls-mode
```

While `skkls-mode` is active, printable ASCII keys (32 through 126) are sent to the server via `skkls-self-insert`, and the returned edit actions update the buffer in place.

## How It Works

- **Direct JSON-RPC transport**: Connects over stdio using `jsonrpc-process-connection` without requiring Eglot.
- **Lazy session startup**: The first printable key in a buffer starts the server process, sends `initialize` and `initialized`, and invokes `workspace/executeCommand` with `command: "inputKey"` and `arguments: [key]`.
- **Atomic buffer edits**: Applies server actions atomically, supporting `insert` (string) and `delete-backward` (non-negative integer bounded by the session start) while signaling an error on unknown or invalid actions.
- **Automatic context reset**: Tracks point, buffer modified tick, `point-min`, and `point-max`; any external cursor movement or buffer edit begins a fresh conversion session.

## License

Licensed under the GNU General Public License v3.0 or later (`GPL-3.0-or-later`). See [LICENSE](LICENSE).
