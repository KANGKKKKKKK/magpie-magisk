<p align="center">
  <img src="tile-app/res/mipmap-xxxhdpi/ic_launcher.png" width="144" height="144" alt="Magpie tile icon">
</p>

<h1 align="center">Magpie for Android</h1>

<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

<p align="center">
  <strong>Turn your Android phone into a pocket AI gateway.</strong><br>
  Connect multiple AI providers through one API, on your phone or over your LAN.
</p>

<p align="center">Start at boot · Crash recovery · Quick Settings tile · Web management panel</p>

<p align="center">
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest"><img src="https://img.shields.io/github/v/release/KANGKKKKKKK/magpie-magisk?style=for-the-badge&amp;label=Release&amp;color=F97316" alt="Latest module release"></a>
  <a href="docs/operations.en.md"><img src="https://img.shields.io/badge/Docs-User%20guide-0284C7?style=for-the-badge" alt="Documentation: user guide"></a>
</p>

<p align="center">
  <a href="#first-install"><img src="https://img.shields.io/badge/Root-Magisk%20%7C%20KernelSU%20%7C%20APatch-E05D44?style=for-the-badge" alt="Root managers: Magisk, KernelSU and APatch"></a>
</p>

<p align="center">
  <a href="#first-install"><img src="https://img.shields.io/badge/Android-arm64-3DDC84?style=for-the-badge&amp;logo=android&amp;logoColor=white" alt="Platform: Android arm64; root required"></a>
  <a href="https://github.com/yetone/magpie"><img src="https://img.shields.io/badge/Powered_by-Magpie-8B5CF6?style=for-the-badge" alt="Powered by the Magpie gateway"></a>
</p>

<p align="center">
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/KANGKKKKKKK/magpie-magisk/ci.yml?branch=main&amp;style=for-the-badge&amp;label=CI" alt="Main branch CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/KANGKKKKKKK/magpie-magisk?style=for-the-badge" alt="Module license"></a>
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/stargazers"><img src="https://img.shields.io/github/stars/KANGKKKKKKK/magpie-magisk?style=for-the-badge&amp;label=Stars&amp;color=EAB308" alt="GitHub stars"></a>
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases"><img src="https://img.shields.io/github/downloads/KANGKKKKKKK/magpie-magisk/total?style=for-the-badge&amp;label=Downloads&amp;color=2563EB" alt="Total release asset downloads, not user count"></a>
</p>

<p align="center">
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest"><strong>Download module</strong></a> ·
  <a href="#magpie-screenshots">Screenshots</a> ·
  <a href="#first-install">First install</a> ·
  <a href="#connect-a-client">Connect a client</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="docs/operations.en.md">Operations guide</a> ·
  <a href="CHANGELOG.md">Changelog (中文)</a>
</p>

---

## Overview

[Magpie](https://github.com/yetone/magpie) gives chat apps one API for multiple AI providers. This root module runs Magpie on your Android phone. Configure your providers once, then connect from the phone or share the API with a tablet or computer on your network.

- **Runs without an open terminal.** The module starts Magpie at boot and restarts it after a crash. If you stop it through the module, it stays off until you start it again or reboot.
- **Local by default.** The API and management panel listen only on the phone's loopback address. LAN mode shares the API but keeps the panel on the phone.
- **DNS and certificates.** The module supplies DNS settings for the gateway's Go requests and bundles Android's existing CA certificates. It doesn't install root certificates or run a DNS server.

## First install

1. **Flash the module and reboot.** Download the versioned `magpie-v*.zip` from [releases](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest), **not** *Source code (zip)*. [Verify it](docs/operations.en.md#verify-the-module-zip), then choose **Modules → Install from storage** and select the ZIP without extracting it. To install the optional tile, press volume up when prompted. Reboot to activate the module and its DNS overlay. Flashing doesn't download the gateway.
2. **Install the gateway binary.** Skip this step if the binary already works. Otherwise, tap **Action** to review the version, source and download size. Tap again within **10 minutes** to confirm. The installer rereads the manifest, checks the file size and SHA-256 hash, and runs the downloaded binary to verify its version before installing it.
3. **Start the service and open the panel.** With the binary ready, tap Action to open the menu. **Volume down** moves to the next item; **volume up** selects it. If the service is stopped, choose **5 · Start**. Once the service is running, choose **6 · Open panel**. If the keys don't work, use the terminal instructions below.
4. **Add a provider.** In Magpie's management panel, sign in to your provider or enter its API credentials, then enable a chat model. If you've already done this, [connect your client](#connect-a-client).

<details>
<summary>Use a phone terminal if Action is missing or the volume keys don't work</summary>

Check whether the gateway binary is ready:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
```

For `state=ready`, skip to starting the service. For `missing` or `broken`, **preview the download without installing**:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

To install from the current manifest, run `su -c 'sh /data/adb/modules/magpie/scripts/install.sh install --yes'`. This can replace a working binary. **Use the plan command for previews.** Without `--yes`, `install` shares the Action button's confirmation window and can start the download.

Start the service, check its status, then open the panel:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/action.sh panel'
```

Look for `running (PID …)` in the status output. The last command opens the verified local URL without sending the password to your browser. With a working binary but no volume-key input, Action **starts or stops the service**. Use the status command to check without toggling it.

</details>

## Connect a client

In a chat app **on the gateway phone**, add an OpenAI-compatible provider. With the default port, use:

| Client field | Value |
| --- | --- |
| Base URL | `http://127.0.0.1:3425/v1` (leave off `/v1` if your client adds it) |
| API key | A label such as `magpie-myapp` identifies the client. It doesn't authenticate requests from loopback. |
| Model | Refresh the model list and choose an `id` from `GET /v1/models`. For a routing group, use its returned name. |

Send `hi` and wait for **a reply from the model**. The panel and model list can work even if your provider credentials are invalid or your quota is exhausted. For Anthropic, Gemini or command-line clients, see [endpoints and example requests](docs/operations.en.md#verify-a-client-on-the-phone-or-lan).

**From a tablet or computer:** create and enable a **gateway key** in Magpie or run `su -c 'magpie gateway-key add tablet'` on the phone. Save the full key privately. Use the same trusted Wi-Fi network or the phone's hotspot. If the phone is in local mode, choose **1** in the Action menu to switch to LAN. Under **2 · Connection info**, verify that only the API listens beyond loopback. Replace `127.0.0.1` in the client with the **phone's LAN IP address** and enter the full key. It needn't be named `Magpie`.

> [!WARNING]
> With the defaults, LAN mode binds the API to `0.0.0.0` (all IPv4 interfaces, not just Wi-Fi). HTTP is unencrypted; don't forward either port to the internet. After switching back to local mode, check the active listeners, not just the saved settings: **both the API and the panel** should listen only on loopback.

## Management panel and module status page

Use **Magpie's management panel** for providers, models and gateway keys. **Action → 6** opens it in your browser. To show its verified address, run `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'` (default: `http://127.0.0.1:3430/`). If it prints nothing, run the self-check; don't sign in at a guessed address. If prompted for a password, read `/data/adb/magpie/data/web.key` (default path) in a trusted root file viewer on the phone. **This isn't the client's API key.**

The **module status page** shows a service snapshot and recent logs, not provider settings. The API address comes from your configuration; any panel URL was verified when the snapshot was taken. Open the module status page in KernelSU WebUI, WebUI-X or another WebUI host. Hosts with `ksu.exec` may open Magpie's management panel after checking its listener; append `#status` to stay on the module status page. A snapshot older than five minutes is stale, not proof the service stopped. An unverifiable process state is shown as unknown; a failed read is not treated as stopped.

<p><a href="docs/panel.png"><img src="docs/previews/status.png" width="268" alt="Module status page: service status and API connection information"></a></p>

*Earlier version of the module status page. Select the image for the full screenshot. Current snapshots omit keys; review logs before sharing.*

## Magpie screenshots

These screenshots illustrate the interface. Versions, settings and statistics may differ from your setup. **Select a preview to view it at full size.**

### General settings

<p align="center"><a href="docs/screenshots/general.png"><img src="docs/screenshots/previews/general.webp" width="760" alt="Magpie General settings: Providers, Routes, Route Groups and Gateway in the sidebar, with theme, accent color and gateway mode controls"></a></p>

*Gateway mode changes which pages appear in the management panel. It doesn't turn on LAN access.*

### Local masking

<p align="center">
<a href="docs/screenshots/privacy-light.jpg"><img src="docs/screenshots/previews/privacy-light.webp" width="300" alt="Light privacy dashboard: traffic from a client through Magpie to providers, followed by individual masking records"></a>
<a href="docs/screenshots/privacy-dark.jpg"><img src="docs/screenshots/previews/privacy-dark.webp" width="300" alt="Dark privacy dashboard: masking statistics, traffic flow and request filters"></a>
</p>

*With [local masking](https://usemagpie.ai/docs/masking) enabled, the dashboard shows request paths and rule matches. Unmatched text, images and file data still reach the provider.*

### MCP router and library

<p align="center">
<a href="docs/screenshots/mcp-light.jpg"><img src="docs/screenshots/previews/mcp-light.webp" width="300" alt="Light MCP library: the hub address, on-demand tools and code mode, followed by configured servers"></a>
<a href="docs/screenshots/mcp-dark.jpg"><img src="docs/screenshots/previews/mcp-dark.webp" width="300" alt="Dark MCP library: the router toggle, server connection status and available tool counts"></a>
</p>

*Under Library → MCP servers, configure the [MCP router](https://usemagpie.ai/docs/mcp-router) with your own servers; none are bundled. Enter the router address in your client's Streamable HTTP MCP settings, not the model's Base URL field.*

### About and updates

<p align="center">
<a href="docs/screenshots/about-light.jpg"><img src="docs/screenshots/previews/about-light.webp" width="300" alt="Magpie About settings: version, check interval, update channel, automatic download and restart"></a>
<a href="docs/screenshots/about-dark.jpg"><img src="docs/screenshots/previews/about-dark.webp" width="300" alt="Magpie About settings: gateway version, automatic updates, release channel, download mirror and update source"></a>
</p>

*The update channel here applies to the gateway. Update the Android module separately through your root manager.*

## Daily use and configuration

- **Service controls:** In the Action menu, **3** restarts the service, **4** stops it, **5** starts it and **7** exits the menu. A missing or broken binary file does not prevent stopping a verified old service; an unknown process state blocks toggling and listener changes. In a terminal or Tasker, use the [service commands](docs/operations.en.md#control-the-service-from-a-shell-or-tasker).
- **Quick Settings tile:** When prompted during flashing, press volume up to install or volume down to skip and cancel any pending tile install. A 15-second timeout leaves any earlier request unchanged. Once installed, open the tile app, grant root access and add **Magpie** in Quick Settings. Long-press the tile for its settings, even if the launcher icon is hidden. [Tile guide (Chinese)](tile-app/README.md).
- **Listening addresses and DNS:** Edit `/data/adb/magpie/scripts/magpie.config`, not the [bundled template](scripts/magpie.config). `MAGPIE_ADDR` sets the API address, `MAGPIE_WEB_ADDR` the panel address and `MAGPIE_DNS` the DNS servers. When sharing the API, set the panel explicitly to loopback. A **root shell** executes this file: use only trusted content and keep its permissions at `0600`. Restart the service after changing addresses or DNS. [Configuration guide](docs/operations.en.md#change-listeners-and-runtime-settings).
- **Updates and removal:** Your root manager uses the [update channel](update.json) for the **module**. For the **gateway**, check with `su -c 'magpie update check'` and update with `su -c 'magpie update'`. Removing the module normally leaves your data, including providers and keys, in `/data/adb/magpie`. If an older setup stores data under `/data/adb/modules/magpie`, [back it up and migrate it **before** updating or removing the module](docs/operations.en.md#keep-your-data-when-updating-or-removing-the-module).

## Troubleshooting

Run the ten read-only checks on the phone to see how the configured addresses compare with the active listeners:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
```

| Symptom | What to check |
| --- | --- |
| Module installed, but gateway not running | Run `install.sh status`. A missing binary is normal after a fresh flash. If the binary is ready, choose **Action → 5** to start it and check `/data/adb/magpie/run/magpie.log`. |
| Phone connects, but tablet times out or gets a 401 | Check the **active API listener** in `[7/10]` and the phone's LAN IP in your client. For a 401, enter the full value of an enabled **gateway key**, not `web.key` or a masked key. |
| Model list loads, but chat fails | Check the provider login, remaining quota and exact model ID. For a 404, check the protocol and make sure the client hasn't added `/v1` twice. |
| DNS connection refused at `[::1]:53` | See which nameservers `[8/10]` finds in `/etc/resolv.conf`. Reboot after flashing so the DNS configuration takes effect. The module doesn't run a DNS server on port 53. |
| Status page or tile is out of date | The module status page shows a snapshot; use the service status command for a live check. For a stale tile, open Quick Settings, then check `[9/10]` for root access and whether the tile app is frozen. |

For more symptoms and log locations, see the [diagnostics guide](docs/operations.en.md#diagnose-problems-with-the-self-check-and-logs). When [reporting a module issue](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose), include your device model, Android and module versions, root manager name and version, and redacted self-check output. **Remove API keys, panel passwords and links containing `?k=` from logs and screenshots.** Report provider, model or account issues to [upstream Magpie](https://github.com/yetone/magpie/issues).

## Development and contributions

The [boot watchdog](service.sh) monitors the gateway; the [service controller](scripts/magpie.service) starts and stops it. The [installer](scripts/install.sh) downloads the binary. The [status page](webroot/index.html) shows a snapshot; the [Quick Settings tile](tile-app/) lets you start or stop the service.

On Linux, `sh tests/run-all.sh` requires Python 3, a JDK with `keytool`, ShellCheck, Node.js 18+, curl and OpenSSL. The suites contain **1129 assertions total** for shell, **470 JVM cases**, 227 Python tests and 18 WebUI tests. These counts describe the suites; pass results depend on the corresponding run. Host tests do not replace Android device checks. See the [test guide (Chinese)](tests/README.md) for dependencies, fixtures and coverage.

To build the module ZIP, set `MAGPIE_KEYSTORE` and `MAGPIE_KS_PASS` for **your own test signing key**, or put a `magpie-tile.apk` with the expected version and signature in the repository root. A fresh clone includes neither. Run `sh build.sh dist`; see the [tile build guide (Chinese)](tile-app/README.md#构建) and [release verification policy (Chinese)](docs/release-policy.md). Don't commit credentials or distribute a test-signed build as an official release.

Include reproduction steps and a regression test with bug fixes. Keep both languages in sync when editing documentation. [Release history](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [Changelog (Chinese)](CHANGELOG.md) · [Module issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues).

The Android module uses the [MIT license](LICENSE). The [Magpie gateway](https://usemagpie.ai) is distributed separately and belongs to its upstream authors. [DeepSeek](https://github.com/deepseek-ai) helped with early scripts and documentation.

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=KANGKKKKKKK/magpie-magisk&type=Date)](https://star-history.com/#KANGKKKKKKK/magpie-magisk&Date)
