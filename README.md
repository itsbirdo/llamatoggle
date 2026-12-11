<div align="center">

<img src="assets/logo.png" width="256" height="256" alt="LlamaToggle logo, a toggle switch with an L on the knob">

# LlamaToggle

*Switch your local llama.cpp model server on and off from the macOS menu bar, so a big model only uses memory while you need it.*

[![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](./LICENSE)
[![Platform](https://img.shields.io/badge/macOS-13%2B-000000?style=flat-square&logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/swift-one%20file-F05138?style=flat-square&logo=swift&logoColor=white)](./main.swift)
[![llama.cpp](https://img.shields.io/badge/runs-llama.cpp-6E56CF?style=flat-square)](https://github.com/ggml-org/llama.cpp)

<img src="assets/menu-bar-states.png" width="720" alt="The three menu bar icon states: Stopped, with an outlined toggle and the knob on the left; Loading, with a spinner; and Running, with a solid toggle and the knob on the right">

</div>

## What is this?

A large local model holds gigabytes of RAM for as long as its server runs, even when it’s idle. LlamaToggle puts a switch in your menu bar: start `llama-server` when you need the model, and stop it when you’re done to get that memory back.

The whole app is a single Swift file. There is no Xcode project, and the only things to install are llama.cpp and Apple’s command line tools.

```
┌────────────────────────────────┐
│ Running on 127.0.0.1:8080      │
│ Stop Server                    │
├────────────────────────────────┤
│ Open Log                    ⌘L │
│ Quit                        ⌘Q │
└────────────────────────────────┘
```

## Features

- **One-click start and stop.** Control `llama-server` from the menu bar. There is no Dock icon and no window.
- **Status at a glance.** The menu bar icon shows whether the server is stopped, loading, or ready, and follows light and dark mode.
- **No leftover servers.** Quitting the app stops the server. If the app crashes, it cleans up the leftover server the next time it opens.
- **Private by default.** The server listens only on `127.0.0.1` and refuses requests from web pages.
- **Works with your tools.** Any OpenAI-compatible client can connect to `http://127.0.0.1:8080/v1`, including [OpenCode](#using-it-with-opencode).
- **Easy to read and change.** One Swift file, built with one script.

## Getting started

<details>
<summary>Requirements</summary>

- **macOS 13 or later.** The default settings assume Homebrew on Apple silicon.
- **Xcode Command Line Tools** for `swiftc`. Install them with `xcode-select --install`.
- **llama.cpp**, from Homebrew or any other `llama-server` executable.
- **A GGUF model** on disk, including every shard of a split model, and enough memory to load it.

</details>

1. Clone the repo and install llama.cpp.

   ```sh
   git clone https://github.com/itsbirdo/llamatoggle.git
   cd llamatoggle
   brew install llama.cpp
   ```

2. Point the app at your model. Open `main.swift` and set `modelDir` and the `-m` filename to your GGUF file. Check that `serverBinary` matches the path printed by `command -v llama-server`.

   ```sh
   command -v llama-server
   open -e main.swift
   ```

3. Build, install, and launch.

   ```sh
   ./build.sh
   open ~/Applications/LlamaToggle.app
   ```

4. Click the toggle icon in the menu bar and choose **Start Server**. When the status reads **Running on 127.0.0.1:8080**, connect your client. Choose **Stop Server** when you’re done.

To open the app automatically, add `~/Applications/LlamaToggle.app` under **System Settings → General → Login Items → Open at Login**. The server still starts only when you choose **Start Server**.

## Configuration

The settings are at the top of `main.swift`. After changing them, run `./build.sh` again and reopen the app. Rebuilding quits any running copy of LlamaToggle and stops its server.

| Setting | What to set |
| --- | --- |
| `serverBinary` | Path to `llama-server`. Defaults to `/opt/homebrew/bin/llama-server`. |
| `modelDir` and `-m` in `serverArgs` | Model directory and GGUF filename. Point `-m` at the first shard of a split model. |
| `port` | Local port. Defaults to `8080` and also sets the port in `healthURL`. |
| `serverArgs` | Server flags, including model alias, context size (`-c`), GPU layers (`-ngl`), the default loopback host (`127.0.0.1`), and `--cors-origins localhost`. |
| `logURL` and `pidFileURL` | Paths for server output and the saved process ID. Defaults are under `~/Library/Logs` and `~/Library/Application Support/LlamaToggle`. |
| `stopTimeout` | Seconds to wait after SIGTERM before force-stopping the server during a menu stop or startup cleanup. Defaults to `10`. |

## Using it with OpenCode

Start the server and wait until it’s ready. Then merge the provider below into `~/.config/opencode/opencode.json` and select `llamacpp/qwen4-uncensored` in OpenCode.

<details>
<summary>OpenCode v2 provider config</summary>

```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "llamacpp": {
      "name": "llama.cpp (local)",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "http://127.0.0.1:8080/v1" },
      "models": {
        "qwen4-uncensored": {
          "name": "Qwen4 35B A3B Uncensored (IQ3_S)",
          "modelID": "qwen4-uncensored",
          "capabilities": { "tools": true, "input": ["text"], "output": ["text"] },
          "limit": { "context": 65536, "output": 8192 }
        }
      }
    }
  }
}
```

</details>

The URL uses LlamaToggle’s default port, and `modelID` matches the default `--alias` in `serverArgs`. Update both if you change those settings. The capabilities and limits describe the example model, so adjust them for a different model or context size. See the [OpenCode provider docs](https://opencode.ai/docs/models/) and the [v1 configuration mapping](https://opencode.ai/docs/migrate-v1/).

## How it works

LlamaToggle launches `llama-server` as a child process, saves its PID, and polls `/health` until the server returns HTTP 200. Stopping the server sends SIGTERM first. **Quit**, or a SIGTERM to LlamaToggle, runs the app’s shutdown handler, which gives the server up to five seconds to exit before sending SIGKILL.

If LlamaToggle crashes or is force-quit, the next launch checks whether the saved PID still belongs to the configured executable. It stops a matching leftover server and removes the PID file.

## Security

- **Local only.** The server binds to `127.0.0.1`, so other devices on your network can’t reach it.
- **No access from web pages.** `--cors-origins localhost` makes the server refuse requests from web pages. Without it, `llama-server` lets any site open in your browser call the model and read its replies. Keep this flag unless you know you need browser access from another origin.
- **No API key by default.** Any program running on your Mac can use the server. To require a key, add `"--api-key", "your-key"` to `serverArgs` and set the same key in your client.

## Troubleshooting

- **Icon hidden behind the notch.** Make room by hiding a few menu bar items, or switch to an app with shorter menus.
- **Port already in use.** Run `lsof -nP -iTCP:8080 -sTCP:LISTEN` to identify the listener. Stop it if it’s yours and you no longer need it, or change `port` in `main.swift`, rebuild, and update your client’s URL.
- **Server exits or stays on Loading model…** Choose **Open Log** or open `~/Library/Logs/LlamaToggle.log`. It contains the server’s stdout and stderr and starts fresh each time you choose **Start Server**.

## License

[MIT](LICENSE). Copy it, change it, and share it.
