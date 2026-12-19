# tinybar

A small launcher and menu bar utility for macOS. Requires macOS 27 or later.

It does eight things and nothing else:

- Application launcher
- Calculator
- Clipboard history, with per-application rewrite rules
- Snippets
- Window management
- Python calculator (expressions evaluated in a read-only sandbox)
- Encode/decode conversions (base64, hex, URI, HTML, JSON, Unicode, Unix time and more)
- GitHub notifications in the menu bar

## Install

Download `tinybar-<version>-macos.zip` from [Releases](https://github.com/akiym/tinybar/releases), unzip it and move `tinybar.app` to `/Applications`. The build is signed with a Developer ID and notarized.

## Build

You need macOS 27 and Xcode 27 (Swift 6.4).

```sh
scripts/bundle.sh
open build/tinybar.app
```

## Usage

The launcher opens with `opt+space`. Type to search applications and commands, or enter an expression to calculate. `p` + Space enters the Python calculator and `c` + Space the converter.

tinybar writes `~/.config/tinybar/config.toml` on first launch and reloads it whenever you save it. The hotkeys for clipboard history, snippets and window management are commented out by default; enable the ones you use.

Window management and automatic pasting need the Accessibility permission (System Settings > Privacy & Security > Accessibility). tinybar shows nothing in the menu bar by itself, so check the permission with `tinybar accessibility`. The CLI is the executable inside the bundle, `/Applications/tinybar.app/Contents/MacOS/tinybar`.

## Documentation

The documentation is written in Japanese.

- [Configuration](docs/configuration.md): the config file, the Accessibility permission, the CLI
- [Launcher](docs/launcher.md): keys, input source, aliases, Python and Convert
- [Clipboard history](docs/clipboard.md): pasting, excluded applications, pausing, rewrite rules
- [GitHub notifications](docs/github.md): tokens in the Keychain, GitHub Enterprise
- [Storage](docs/storage.md): what is saved, and how it is encrypted
- [Development](docs/development.md): development builds, signing, tests, CI, releases

## License

MIT. `tinybar.app` bundles the license texts of the third-party works it ships under `Contents/Resources/ThirdPartyLicenses/`.
`safeeval.py` is derived from [pwntools](https://github.com/Gallopsled/pwntools) (MIT); its license is in the file header.
