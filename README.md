<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="EtherDot icon">
</p>

<h1 align="center">EtherDot</h1>

<p align="center">
  A small macOS menu bar app that shows, at a glance, whether you are on Ethernet or Wi-Fi<br>
  and which network you are actually connected to.
</p>

<p align="center">
  <a href="https://github.com/tfig-dev/EtherDot/releases/latest"><img src="https://img.shields.io/github/v/release/tfig-dev/EtherDot?label=download" alt="Latest release"></a>
  <a href="https://github.com/tfig-dev/EtherDot/actions/workflows/ci.yml"><img src="https://github.com/tfig-dev/EtherDot/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13 or later">
</p>

<p align="center">
  <img src="docs/screenshots/menu.png" width="296" alt="The EtherDot menu">
  &nbsp;&nbsp;
  <img src="docs/screenshots/details.png" width="330" alt="Connection details popover">
</p>

macOS shows a Wi-Fi icon in the menu bar even when your traffic is going over a cable. EtherDot fixes
that: plug in Ethernet and the icon becomes an RJ45 port; unplug it and it turns back into the Wi-Fi icon.

<p align="center">
  <img src="docs/screenshots/menubar.png" width="580" alt="EtherDot in a real macOS menu bar: the RJ45 icon while Ethernet is connected, the Wi-Fi icon when only Wi-Fi is connected">
</p>

<p align="center">
  <img src="docs/menubar-icons.png" width="560" alt="EtherDot menu bar icons: an RJ45 port when Ethernet is connected, the Wi-Fi icon otherwise, in light and dark menu bars">
</p>

## Features

- **Honest menu bar icon.** Ethernet connected: an RJ45 port. Only Wi-Fi connected: the standard Wi-Fi
  icon. Ethernet always takes priority, the same rule macOS Network Settings uses.
- **Real network names.** The Wi-Fi network name (SSID) and the Ethernet network service name
  (for example "USB 10/100/1000 LAN"), never just "Wi-Fi" or "Ethernet".
- **Details on hover.** Rest the pointer on a connection to see status, interface, IP address and
  subnet, router, DNS, link speed and duplex, signal, channel and width, security and MAC address
  (the private Wi-Fi address when macOS uses one), in a popover beside the menu, on whichever side of
  the screen has the most room.
- **Advanced details** (Settings › General): noise and signal-to-noise ratio, PHY mode (Wi-Fi 4/5/6/6E/7),
  BSSID, country, IPv6, MTU and hardware MAC, much like the Option-click Wi-Fi menu.
- **A familiar Wi-Fi section.** On/off switch, known networks and other networks, laid out like the
  system Wi-Fi menu.
- **Launch at login**, in Settings › General.
- **Built-in updates** through [Sparkle](https://sparkle-project.org), served from this repository's
  GitHub Releases. Check by hand in Settings › Updates or About.
- **Light on resources.** No polling: under 0.05% of one CPU core while idle, enforced by CI
  ([details](docs/PERFORMANCE.md)).
- **Compact and native.** A short menu, a three-tab Settings window, no Dock icon.

Coming soon:

- **Network adapters**: detect USB hubs, docks and Wi-Fi dongles as they are plugged in and add them to the app.
- **Live traffic**: upload and download speed, refreshed every second, in the menu and optionally next to the icon.

<p align="center">
  <img src="docs/screenshots/settings-general.png" width="400" alt="Settings: General">
  <img src="docs/screenshots/settings-about.png" width="400" alt="Settings: About">
</p>

## Requirements

- macOS 13 Ventura or later
- Apple silicon or Intel (the app is a universal binary)

## Installation

### Download the DMG

1. Download `EtherDot-x.y.z.dmg` from the [latest release](https://github.com/tfig-dev/EtherDot/releases/latest).
2. Open the DMG and drag **EtherDot** onto the **Applications** folder.
3. Launch EtherDot from Applications. It appears in the menu bar; there is no Dock icon.

### Homebrew

```bash
brew tap tfig-dev/etherdot https://github.com/tfig-dev/EtherDot
```

```bash
brew trust tfig-dev/etherdot
```

```bash
brew install --cask etherdot
```

The `brew trust` step is only needed on recent Homebrew versions, which refuse casks from third-party
taps until you trust them.

The cask lives in this repository (`Casks/etherdot.rb`) and is updated by the release pipeline.

### First launch (unsigned build)

EtherDot is currently distributed **without an Apple Developer ID signature**, so macOS blocks the
first launch with a message that the app cannot be verified. This is expected. To open it:

- **macOS 13 and 14:** in Applications, right-click (or Control-click) EtherDot, choose **Open**, then
  **Open** again in the dialog.
- **macOS 15 and later:** try to open the app once, then go to **System Settings › Privacy & Security**,
  scroll to the Security section and click **Open Anyway** next to the EtherDot message. Confirm with
  your password or Touch ID.

You only need to do this once. If you prefer the terminal, this removes the quarantine flag instead:

```bash
xattr -dr com.apple.quarantine /Applications/EtherDot.app
```

### Wi-Fi network names

macOS only tells an app the name of the Wi-Fi network if the app has Location permission. Choose
**Show Wi-Fi Network Names…** in the menu (or **Settings › General › Allow Location Access…**) and
approve the prompt. EtherDot never reads or stores your location; without the permission everything
else still works and the Wi-Fi row is labelled "Wi-Fi network".

## Updates

EtherDot checks for updates daily and installs them after verifying their signature; change this or check
by hand in **Settings › Updates**. With Homebrew, `brew upgrade --cask etherdot` also works.

## Known issues and limitations

- **No Apple Developer ID signature.** Releases are signed with EtherDot's own self-signed
  certificate, which Gatekeeper does not recognise, so the first launch needs "Open Anyway"
  (see [First launch](#first-launch-unsigned-build)).
- **Wi-Fi names need Location permission.** Without it the Wi-Fi row reads "Wi-Fi network" and the
  list of nearby networks stays empty. Up to 1.0.1 builds were ad-hoc signed, so macOS asked again
  after every update. From 1.1.0 the signing identity is stable: you approve it once more when
  updating to 1.1.0, and then it stays.
- **No Personal Hotspot section.** macOS has no public API for it.
- **Joining networks.** Open networks and networks whose password is already saved join directly;
  anything that needs a password typed opens Wi-Fi Settings.
- **Live traffic and adapter detection** are not in this version; see [ROADMAP.md](ROADMAP.md).

Release history is in [CHANGELOG.md](CHANGELOG.md).

## Development

Building from source, project layout, scripts, making a release and the signing secrets are in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Author

Made by [Tiago Figueiredo](https://github.com/tfig-dev).
