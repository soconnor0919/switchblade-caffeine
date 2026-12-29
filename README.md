# Caffeine for Switchblade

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

## Install or remove

From a Git checkout, follow the [build instructions](#build-and-test) and run `make install`. This builds the native helper, macOS action handler and WebAssembly plugin before installing them together.

The Apple silicon archive includes a locally signed development build for macOS 15 or newer. From the extracted directory run `python3 install.py` with Switchblade installed in Applications. The installer verifies the binaries and module, pairs the action handler with this installation, and saves the previous pack under `~/.config/switchblade/backups/`. Reopen the launcher. Reassign any shortcuts from the old nine-command version to **Toggle Caffeine**.

To remove, run **Decaffeinate** first or use `~/.config/switchblade/extensions/caffeine/caffeine stop`. Delete the folder `~/.config/switchblade/extensions/caffeine/` and reopen the launcher.

## How it works

Both the native helper and the WASM build compile the same duration grammar in `duration.blood`. Search passes the validated whole-second count to the action handler. No network service or language model interprets the text.

The [Switchblade inline plugin](https://github.com/anomalyco/switchblade/blob/dev/docs/PLUGINS.md) is written in Blood and compiled to WebAssembly. It checks the query locally and requests status only for Caffeine searches. The native timer keeps the display and system awake using a macOS idle sleep assertion. It exits on stop or expiry. There is no login item or JavaScript runner.

During a session the owner listens on `127.0.0.1:48671` for read-only status requests. It holds a single follow-up request until the displayed minute or session changes, or for up to 20 seconds. No query text is sent over HTTP. Local processes that know the request format can read the timer state. If that port is occupied, the helper declines to start. A failed connection normally means Caffeine is off. The CLI command `~/.config/switchblade/extensions/caffeine/caffeine status` uses the private Unix socket independently.

Selected actions use a per-install macOS URL scheme registered to **Caffeine Actions.app** inside the pack. It accepts only the five Caffeine operations and passes arguments directly to the native executable. The scheme is unique to this installation. Like other macOS URL handlers, it can be invoked by other local apps that know its name.

## Build and test

Use Blood 0.0.25, Xcode command line tools, Python 3, a native wasm-ld and the [Switchblade SDK checkout](https://github.com/anomalyco/switchblade). Set `SB_SDK` to that checkout and put wasm-ld on PATH. The default SDK directory is `~/Projects/switchblade`. Switchblade itself must be installed in `/Applications`.

```sh
export SB_SDK="$HOME/Projects/switchblade"
make check
make install
```

- `make check` builds both components and runs Blood, simulated sleep control and manifest tests. It also runs `make check-wasm` to verify the actual compiled plugin’s previews and actions in the Switchblade interpreter without opening a window.
- `make check-ui` opens an isolated Switchblade dev panel. It routes actions to a test helper with IOKit disabled and tests search results, state changes and live updates on a separate port.
- `make install` builds and installs locally.
- `make archive` writes `build/Switchblade-Caffeine.zip`.
