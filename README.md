<p align="center">
  <img src="Assets/CodexPeekIcon.png" width="96" alt="CodexPeek icon">
</p>

<h1 align="center">CodexPeek</h1>

<p align="center">
  <strong>A tiny macOS menu bar for checking Codex usage without breaking focus.</strong>
</p>

<p align="center">
  Built for people who want one quick answer while coding: how much is left, and when does it reset?
</p>

<p align="center">
  <img src="docs/assets/codexpeek-menubar.png" width="220" alt="CodexPeek menu bar item showing remaining usage and reset time">
</p>

## What It Shows

CodexPeek lives in the macOS menu bar and keeps the most useful numbers close:

- Remaining quota in the current 5-hour window
- A compact half-gauge for the remaining percentage
- Reset time for the current window

Click the menu bar item to open a larger panel with:

- `5小时`: remaining quota, percentage, reset time
- `1周`: remaining quota, percentage, weekly update date
- Last sync time
- A quick exit button

## Visual Style

The app uses a simple status language:

- Green when remaining quota is healthy
- Red when remaining quota drops below 20%
- Half-circle gauges for percentage
- Large centered numbers for quick reading

## Install

Requirements:

- macOS 13 or newer
- Codex installed locally and already signed in

Open the packaged app:

```sh
open .build/CodexPeek.app
```

If macOS blocks the first launch, right-click the app and choose `Open`.

## Build From Source

```sh
./Scripts/package-app.sh
open .build/CodexPeek.app
```

Run during development:

```sh
swift run CodexPeek
```

Run a one-shot terminal check:

```sh
swift run CodexPeek -- --print
```

If SwiftPM cannot find the active macOS SDK, use the direct build script:

```sh
./Scripts/build.sh
.build/manual/CodexPeek
```

Create a local release zip:

```sh
./Scripts/package-release.sh
```

## How It Reads Usage

CodexPeek reads usage from the local Codex app server:

1. Starts `codex app-server`
2. Initializes JSON-RPC
3. Calls `account/rateLimits/read`
4. Calls `account/read`

If your `codex` executable is not on the app PATH, set:

```sh
CODEX_BIN=/path/to/codex
```

## Privacy

CodexPeek reads local usage data and renders it on your machine. Tokens, prompts, cookies, and usage data are not sent to any third-party service.

## Verify

```sh
swift test
swift build
./Scripts/build.sh
./Scripts/package-app.sh
```

## Credits

This project is based on the open-source project [CodexGlance](https://github.com/Leoccino/CodexGlance) and has been customized with a different product name, visual presentation, and menu bar interaction model.
