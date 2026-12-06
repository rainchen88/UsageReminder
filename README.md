# UsageReminder · 久坐提醒

![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)
![Swift](https://img.shields.io/badge/swift-6-orange)
![License](https://img.shields.io/badge/license-MIT-green)
![Release](https://img.shields.io/badge/release-v0.7.2-brightgreen)

**[中文文档](README.zh-CN.md)**

A lightweight macOS app that tracks keyboard and mouse activity, shows how long you’ve been at your screen, and reminds you to drink water, stand up, or take a short eye break.

<p align="center">
  <img src="docs/images/icon.png" width="128" alt="UsageReminder icon">
</p>

No permissions required. No network. No accounts. All data stays in a local JSON file.

## ✨ Features

- **Real activity tracking** — reads the system's HID idle time; sleep and lock screen are handled automatically
- **Always-on Dynamic Island** — a capsule at the top of the screen shows your current session. On a MacBook with a notch, the collapsed capsule aligns with the bottom of the menu bar by default. Use **Appearance → Notch capsule height adjustment** to shorten it.
- **Everything lives in the island** — left-click expands a mini dashboard (session, today, next reminder countdown); right-click opens the full settings panel. No menu-bar icon at all
- **Reminders expand from the island** — water/stand alerts spring out of the capsule with a close button; modal alert and banner styles also available
- **Multi-display reminders** — in **Reminders → Reminder display**, choose **Prefer notch display** (default), **Primary display**, or **Display under pointer**. The setting applies to Island and Alert. macOS places notification banners.
- **Custom reminder intervals** — enter your own minutes in **General**. Defaults are 45 minutes for water, 60 for standing, and 15 between repeat reminders. The idle break threshold is 5 minutes by default.
- **Persistent stand warning** — the always-on capsule shows a red icon and elapsed overtime when a stand break is overdue. It clears when you take a break and respects pause, quiet hours, and fullscreen quiet mode.
- **Session recovery** — lock and sleep pause tracking. An interruption shorter than the configurable 3-minute threshold resumes the session. At or above that threshold, the next session starts fresh. A quick app restart on the same boot can resume a recent session.
- **Multi-slot quiet hours** — lunch-break, evening and overnight presets in any combination (midnight-crossing supported); reminders pause, tracking continues
- **Positive reinforcement** — a cheerful notification when you actually take that break
- **Menu-bar dashboard** — current streak, countdown to next reminder, today's totals, last 7 days at a glance
- **Stats window** — 7-day bar chart + today's details (SwiftUI Charts)
- **Health tips** — every reminder ships with a random eye/neck/hydration tip
- **Bilingual UI** — follows your system language (中文 / English)
- **Launch at login** — one click in the menu
- **Universal binary** — Apple Silicon & Intel

## 20-20-20 eye breaks

1. Right-click the island and open **General → 20-20-20 eye break**. The feature is off by default.
2. After 20 minutes of continuous screen use, the island reminds you to look about 20 feet (6 meters) away. Click **Rest now** for a 20-second countdown. A sound marks the end.
3. Use **Preview** next to the switch to try the countdown immediately.

With the feature enabled, open the island dashboard to start an eye break anytime or choose **I just rested**. Completing the countdown or logging a break restarts the 20-minute eye reminder interval. Water and standing reminders keep their own schedules.

Eye-break reminders respect pause, quiet hours, and automatic fullscreen quiet mode. Starting the eye-break countdown leaves your usage session running.

## 📸 Screenshots

| Dynamic Island (idle) | Island reminder | Settings (right-click) |
| --- | --- | --- |
| <img src="docs/images/island-pill.png"> | <img src="docs/images/island-reminder.png" width="300"> | <img src="docs/images/settings-panel.png" width="240"> |

| Stats window |
| --- |
| <img src="docs/images/stats-window.png" width="300"> |

Left-click the island to open the dashboard and right-click for settings.

The collapsed island shows status and elapsed use on opposite sides of the camera notch. Expanded cards keep their text below the notch and share the same spacing, typography, and controls. Same-screen transitions move the outline and contents together and respect macOS Reduce Motion.

## 📦 Install

1. Download `UsageReminder-x.x.x.dmg` from [Releases](https://github.com/rainchen88/UsageReminder/releases)
2. Open the DMG and drag `久坐提醒.app` onto the `Applications` folder
3. First launch: **right-click → Open** (the app is not notarized yet)
4. Requires **macOS 14+**

## 🔧 Build from source

```bash
git clone https://github.com/rainchen88/UsageReminder.git
cd UsageReminder
bash Tests/run.sh # timing and configuration regression tests
./build.sh        # produces 久坐提醒.app (universal binary) and a DMG
```

Requires Xcode Command Line Tools (`xcode-select --install`).

## 🧠 How it works

- Idle time comes from `IOHIDSystem → HIDIdleTime` (IOKit) — no Accessibility or Input Monitoring permission needed
- Polls every 5 seconds; idle ≥ break threshold ⇒ break recorded, streak resets
- Data lives in `~/Library/Application Support/UsageReminder/` (`config.json` + `data/stats.json`)
- The island uses a borderless AppKit panel pinned to the top center of the selected screen. Strong alerts use an AppKit panel, and gentle mode uses macOS notifications.

## 🗺 Roadmap

- [ ] Mac App Store release (sandbox: migrate alerts to `UNUserNotificationCenter`)
- [ ] Notarized Developer ID build
- [ ] Weekly/monthly report view
- [ ] Focus-mode awareness (auto-pause during meetings)

Contributions and issues welcome!

## 📄 License

MIT
