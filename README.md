# Caffeine for Switchblade

Keep your Mac and display awake for a set time or until you stop the session. Type `caf 30m` in [Switchblade](https://anoma.ly/switchblade/), then press Return on the 30-minute timer. Search for `caf` again to see the time remaining or extend the timer.

## Install from GitHub

Requires an Apple silicon Mac running macOS 15 or later with [Switchblade](https://anoma.ly/switchblade/) in `/Applications`. Tested with Switchblade 0.1.9. Open it once before installing.

```sh
switchblade ext install github:soconnor0919/switchblade-caffeine
```

Approve the Terminal prompt. Type `caf 30m` in Switchblade and press Return on the 30-minute timer. That first command downloads the Mac helper and starts the timer automatically.

- **First-use timers** — type `caf 15m`, `caf 30m`, `caf 1h` or `caf 2h` and press Return. Check the displayed duration because Switchblade can suggest partial matches.
- **Other durations on first use** — type `caf`, press Tab on **Toggle Caffeine**, enter a duration like `45m` or `an hour and a half`, then press Return.
- **Start without a timer** — type `caf` and press Return on **Toggle Caffeine**.
- **Check without starting a session** — search `caf status` and choose **Check Caffeine Status**.

From the next launch, live status and the full duration parser are available directly in search. Try `caf 45m` or `caf half an hour`.

If Terminal says `command not found: switchblade`, run `export PATH="/Applications/Switchblade.app/Contents/MacOS:$PATH"` and repeat the command in the same window.

### What happens on first use

[Switchblade’s GitHub installer](https://github.com/anomalyco/switchblade/blob/v0.1.9/src/extensions/ext_cli.blood#L427-L498) can fetch a manifest and a WebAssembly module. Caffeine also uses a native sleep helper and an app to handle actions from search. The [first-use installer](setup.rb) runs with macOS’s built-in Ruby only when you execute a command. It downloads the prebuilt package from the same release, checks its SHA-256 against the manifest, and registers a unique local URL scheme. The binaries use ad hoc signatures and have not been notarized by Apple.

The installed extension can run the helper, read status from `127.0.0.1:48671`, open its own action URLs and show notifications. The installer removes itself. If the download fails, retry the same command.

## Install from source

These steps target **Apple silicon Macs running macOS 15 or later**. Install Switchblade in `/Applications` and open it once. You’ll also need Python 3, [Homebrew](https://brew.sh/) and the Xcode Command Line Tools. If `xcode-select -p` fails, run `xcode-select --install` and finish the installation before continuing.

### 1. Get the source and build tools

Run these commands in Terminal. The second checkout provides the Switchblade plugin SDK. You only need to build Caffeine.

```sh
git clone https://github.com/soconnor0919/switchblade-caffeine.git
cd switchblade-caffeine
brew install lld
mkdir -p build/.blood
git clone --depth 1 --branch v0.1.9 https://github.com/anomalyco/switchblade.git build/.blood/sdk
```

Install [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25) if you don’t already have it. The installer’s `--no-default` option preserves your existing default compiler.

```sh
curl -fsSL https://raw.githubusercontent.com/anomalyco/blood/v0.0.25/tools/install/install.sh -o build/install-blood.sh
sh build/install-blood.sh --version 0.0.25 --no-default
```

### 2. Build and install

Run this block in the `switchblade-caffeine` directory. The environment settings apply to the current terminal session.

```sh
export SB_SDK="$PWD/build/.blood/sdk"
export SWITCHBLADE_BLOOD="$HOME/.blood/toolchains/v0.0.25/blood"
export PATH="$(dirname "$SWITCHBLADE_BLOOD"):$(brew --prefix lld)/bin:$PATH"
make check && make install
```

The installer builds and installs the native helper, macOS action handler and WebAssembly plugin together. It registers the action handler and places the extension in `~/.config/switchblade/extensions/caffeine/`. A previous installation is backed up under `~/.config/switchblade/backups/`.

### 3. Verify the installation

Reopen the launcher and type `caf`. You should see **Toggle Caffeine** and the current status. To check the installation from Terminal without starting a session, run

```sh
/Applications/Switchblade.app/Contents/MacOS/switchblade ext validate "$HOME/.config/switchblade/extensions/caffeine"
"$HOME/.config/switchblade/extensions/caffeine/caffeine" status
```

If `wasm-ld` or the Blood standard library can’t be found, rerun the three `export` lines in step 2 and check `wasm-ld --version` and `blood --version`.

## Usage

Search for **caf** on macOS. **Toggle Caffeine** starts an indefinite session or ends the current one. Press **Tab** on that command to enter a duration instead. Try `30m`, `1h 20m`, `half an hour` or `for the next twenty-five minutes`.

| Search | Results |
| --- | --- |
| `caf` while off | Current state and 15-minute, 30-minute, 1-hour and 2-hour presets |
| `caf` with a timer | Time remaining, local end time, Decaffeinate, Extend by 15 or 30 minutes, and Extend by… |
| `caf` while on indefinitely | Until stopped, Decaffeinate and options to switch to a timer |
| `caf half an hour` | Start a 30-minute timer or replace the current session |
| `hf hr`, `caf hf hr` or `extend hf hr` | Start a 30-minute timer or add 30 minutes with `extend` |
| `keep my Mac awake for an hour and a half` | Start a 90-minute timer |
| `1h05` or `1 hr + 5 mins` | Start a 65-minute timer |
| `extend by three quarters of an hour` | Add 45 minutes to a timed session |
| `add a couple of hours` | Add 2 hours to a timed session |
| `decaf` | End an active session |
| `caf status` | Show the current state. Press Return on the status row to refresh, or use ⌘K for the exact remaining time. |

You can type a duration on its own. Search previews the interpreted time before you run it. Combine seconds, minutes, hours, days and weeks with numbers, English number words, decimals or fractions. For example, `1½h`, `1 1/2 hrs`, `1.5 hours` and `one and a half hours` all mean 90 minutes. A final fraction inherits the last unit, so `a minute and a half` means 90 seconds. Include a unit for each ordinary number. Clock times and bare numbers have no default interpretation.

For an inline action, select the matching row before pressing Return. Switchblade keeps the previous selection when inline results arrive, which can leave a dictionary or web search selected. The native toggle is available immediately. The other rows appear after Switchblade’s search delay.

Time rounds up to the next minute and updates while the results stay open. The timer accepts 1 second through 365 days. Closing Switchblade leaves the session running. Explicit sleep, closing the lid and low battery can still put the Mac to sleep. Only this extension’s assertions are affected. Switchblade’s built-in Keep Awake is independent.

## Update or uninstall

To update, repeat the [GitHub installation](#install-from-github). Choose **Check Caffeine Status** to apply the update without toggling a session. The previous installation is saved under `~/.config/switchblade/backups/`.

For a source installation, run `git pull --ff-only` from the checkout and repeat the build and install step. If you used the old nine-command version, reassign its shortcuts to **Toggle Caffeine**.

To uninstall, run **Decaffeinate** or use `~/.config/switchblade/extensions/caffeine/caffeine stop`. Delete `~/.config/switchblade/extensions/caffeine/` and reopen the launcher. If you haven’t run your first command yet, remove `~/.config/switchblade/extensions/caffeine-setup/` instead.

## How it works

Both the native helper and the WASM build compile the same duration grammar in `duration.blood`. Search passes the validated whole-second count to the action handler. No network service or language model interprets the text.

The [Switchblade inline plugin](https://github.com/anomalyco/switchblade/blob/dev/docs/PLUGINS.md) is written in Blood and compiled to WebAssembly. It checks the query locally and requests status only for Caffeine searches. The native timer keeps the display and system awake using a macOS idle sleep assertion. It exits on stop or expiry. There is no login item or JavaScript runner.

During a session the owner listens on `127.0.0.1:48671` for read-only status requests. It holds a single follow-up request until the displayed minute or session changes, or for up to 20 seconds. No query text is sent over HTTP. Local processes that know the request format can read the timer state. If that port is occupied, the helper declines to start. A failed connection normally means Caffeine is off. The CLI command `~/.config/switchblade/extensions/caffeine/caffeine status` uses the private Unix socket independently.

Selected actions use a per-install macOS URL scheme registered to **Caffeine Actions.app** inside the pack. It accepts only the five Caffeine operations and passes arguments directly to the native executable. The scheme is unique to this installation. Like other macOS URL handlers, it can be invoked by other local apps that know its name.

## Development

- `make check` builds both components and runs Blood, simulated sleep control and manifest tests. It also runs `make check-wasm` to verify the actual compiled plugin’s previews and actions in the Switchblade interpreter without opening a window.
- `make check-ui` opens an isolated Switchblade dev panel. It routes actions to a test helper with IOKit disabled and tests search results, state changes and live updates on a separate port.
- `make install` builds and installs locally.
- `make archive` writes `build/Switchblade-Caffeine.zip`.
- `make release-assets TAG=v0.1.2` prepares and tests `build/release/switchblade.toml` and `build/release/Caffeine-macos-arm64.zip` locally. Use the intended release tag. Publish both files together on the matching GitHub release. The manifest pins the archive URL and checksum.

## License

[MIT](LICENSE)
