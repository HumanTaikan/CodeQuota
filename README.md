<!--
  Title: CodeQuota — Track Claude Usage Limits | macOS Menu Bar App
  Description: Native macOS menu bar app to monitor your Claude Pro/Max usage in real time. OAuth setup — no cookies required. Open source.
  Keywords: claude usage tracker, claude pro usage monitor, ai usage monitor macos, claude rate limit tracker, claude usage limits, claude 5-hour session tracker, macos menu bar app ai, claude max usage, claude code usage tracker, track ai quota macos, rate limited claude
-->

<p align="center">
  <img src="assets/banner.png" alt="CodeQuota — Claude usage tracking for macOS" width="800">
</p>

<p align="center">
  <a href="https://github.com/StephaneBernard/CodeQuota/releases/latest"><img src="https://img.shields.io/github/v/release/StephaneBernard/CodeQuota" alt="Release"></a>
  <img src="https://img.shields.io/badge/swift-5.9-F05138?logo=swift&logoColor=white" alt="Swift">
  <a href="https://github.com/StephaneBernard/CodeQuota/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="License"></a>
</p>

---

<p align="center">
  <img src="assets/app-screenshot.png" alt="CodeQuota main panel showing Claude usage" width="380">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="assets/app-screenshot-settings.png" alt="CodeQuota settings view with connected accounts" width="380">
</p>

---

## Why CodeQuota?

You're deep in a Claude Code session, shipping features — and suddenly: "Usage limit reached." No warning. No countdown. Your flow is broken.

The official dashboards are buried. Checking usage means context-switching, logging into web portals, and doing mental math. There has to be a better way.

**CodeQuota puts your Claude usage front and center — a glanceable fuel gauge that lives in your menu bar.**

## Feature Highlights

| Glanceable | Privacy-first | Real-time | OAuth — No cookies |
|---|---|---|---|
| Usage % + reset time right in your menu bar | All data stays on your Mac. Zero telemetry | Polls Claude usage automatically | Proper auth flow, no dev tools required |

### Full Feature List

- **Menu bar usage indicator** — colored status circle + percentage + optional reset countdown, visible at a glance
- **Claude usage tracking** — monitors 5-hour rolling session, weekly all-models limit, and weekly Fable limit
- **Multiple metrics at once** — show several metrics side by side, with reset countdowns grouped per provider
- **Configurable display** — choose which metrics appear in the menu bar; toggle reset time on or off
- **Color-coded progress bars** — green (<50%), yellow (50-80%), red (>80%)
- **OAuth authentication** — Anthropic PKCE. No cookies, no session keys, no browser dev tools
- **Automatic updates** — Sparkle-based in-app updates, signed with EdDSA
- **Dark, minimal UI** — borderless panel with rounded corners, consistent dark theme

**Who is this for?**

- Developers using **Claude Code**, Claude.ai, or the Claude desktop app with a Pro or Max subscription
- Power users who rely on AI assistants daily and want to avoid surprise rate limits

## Installation

### Download

Grab the latest `.dmg` from [GitHub Releases](https://github.com/StephaneBernard/CodeQuota/releases), open it, and drag CodeQuota to your Applications folder.

> Since CodeQuota is ad-hoc signed (no Apple Developer account), you'll need to right-click the app and select **Open** the first time you launch it.

Once installed, CodeQuota keeps itself up to date through Sparkle — new releases are detected automatically, or on demand via **Settings → Check for Updates**.

### Build from Source

Requires macOS 13.0 (Ventura) or later and Xcode 15.0+.

```bash
git clone https://github.com/StephaneBernard/CodeQuota.git
cd CodeQuota
open CodeQuota.xcodeproj
# Build and run with Cmd+R
```

To build a Release binary and install it straight into `/Applications`:

```bash
./scripts/install-local.sh
```

## Setup

### Connect Anthropic (Claude Pro / Claude Max)

1. Launch CodeQuota — it appears in your menu bar
2. Click the menu bar icon, then **Settings**
3. Click **Connect** next to Anthropic — this opens the authorization page in your browser
4. Authorize the app, copy the code shown on the page
5. Paste the code into the app and click **Submit**

CodeQuota uses Anthropic's OAuth PKCE flow (the same one used by Claude Code) to authenticate. No cookies or session keys required.

### Choose Your Menu Bar Metrics

In Settings under **Menu Bar**, select which usage metrics are displayed in your status bar:

- Claude — 5-Hour Session
- Claude — Weekly All Models
- Claude — Weekly Fable

### Show Reset Time

The **Show reset time** toggle (on by default) controls whether the reset countdown is displayed next to the percentage in the menu bar. Turn it off for a more compact display.

## How It Works

### Claude (Anthropic)

Once authenticated, CodeQuota polls the Anthropic usage API in the background. It tracks three metrics: your 5-hour rolling session utilization with a reset countdown, your 7-day usage across all Claude models, and your 7-day Fable-specific usage. These are the same limits that apply across Claude Code, Claude.ai, the desktop app, and the mobile app — they all share the same quota.

### Data & Security

All credentials are stored locally on your Mac in UserDefaults. Anthropic tokens are refreshed automatically. No data is sent to any third-party servers — no telemetry, no analytics, no cloud sync.

> **Note:** Credentials are currently stored in `UserDefaults`. Migration to macOS Keychain for encrypted credential storage is planned for a future release.

## FAQ

### Does CodeQuota consume any Claude tokens?

No. CodeQuota only reads usage data from the Anthropic API. It does not make any AI model requests.

### Do I need to copy cookies or session keys?

No. Unlike most Claude usage trackers that require you to dig into browser dev tools and copy session cookies, CodeQuota uses proper OAuth authentication. Just click **Connect** and authorize in your browser — that's it.

### Does it work with Claude Code?

Yes. All Claude platforms — Claude Code, Claude.ai, the desktop app, and the mobile app — share the same underlying usage limits. CodeQuota monitors them all.

### What plans are supported?

CodeQuota works with **Claude Pro** and **Claude Max** subscriptions.

### Is my data sent anywhere?

No. Everything stays on your Mac. No telemetry, no analytics, no cloud sync. All credentials are stored locally.

## Project Structure

```
CodeQuota/
├── CodeQuotaApp.swift             # App entry point + Sparkle updater setup
├── AppDelegate.swift              # Menu bar + borderless panel setup
├── ContentView.swift              # Main panel UI (Claude section)
├── SettingsView.swift             # Settings UI (account, metrics, updates)
├── UsageIconView.swift            # Menu bar icon (configurable metrics + reset time)
├── UpdaterViewModel.swift         # Sparkle updater state for the UI
├── ClaudeUsageManager.swift       # Claude usage data fetching
├── ClaudeUsageParser.swift        # Claude usage response parsing
├── AnthropicAuthManager.swift     # Anthropic OAuth PKCE authentication
├── PKCEHelper.swift               # PKCE challenge generation
├── MenuBarMetric.swift            # Menu bar metric selection and settings
├── Assets.xcassets/               # App icon and asset catalog
├── Info.plist                     # App configuration + Sparkle feed
└── CodeQuota.entitlements         # Sandbox permissions
scripts/
└── install-local.sh               # Local Release build installed to /Applications
.github/
└── workflows/
    ├── test.yml                   # Tests on push and pull request
    └── release.yml                # Tag-based release (DMG + ZIP + appcast)
```

## Releasing

Releases are produced by GitHub Actions on any `v*.*.*` tag:

```bash
git tag v0.3.0
git push origin v0.3.0
```

The workflow stamps the version from the tag, builds, packages a DMG and a Sparkle ZIP, signs the update with the repository's `SPARKLE_PRIVATE_KEY` secret, regenerates `appcast.xml`, and publishes all three as release assets. The app's Sparkle feed points at `releases/latest/download/appcast.xml`, so shipping a release is enough for existing installs to see the update.

## Contributing

Contributions are welcome! Here's how to get started:

1. Fork the repo and clone it locally
2. Open `CodeQuota.xcodeproj` in Xcode 15+
3. Build and run with `Cmd+R` (requires macOS 13.0+)
4. Make your changes and submit a pull request

Check the [open issues](https://github.com/StephaneBernard/CodeQuota/issues) for ideas on what to work on, or open a new issue to discuss a feature or bug fix before starting.

## Credits

CodeQuota was originally created by [Simão L. Lúcio](https://github.com/simaolucio). This fork tracks Claude usage only.

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
