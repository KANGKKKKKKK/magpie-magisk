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
  <a href="#first-install">First install</a> ·
  <a href="#connect-a-client">Connect a client</a> ·
  <a href="#magpie-screenshots">Screenshots</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="docs/operations.en.md">Operations guide</a> ·
  <a href="CHANGELOG.md">Changelog (中文)</a>
</p>

---

## Overview

Set up your providers once in the [Magpie gateway](https://github.com/yetone/magpie), then use the same API from different chat apps. This module installs and runs the gateway on an Android phone.

- **Runs without an open terminal.** The module starts Magpie at boot and restarts it after a crash. If you stop it through the module, it stays off until you start it again or reboot.
- **Local by default.** The API and management panel listen only on the phone's loopback address. LAN mode shares the API but keeps the panel on the phone.
- **DNS and certificates.** The module supplies DNS settings for the gateway's Go requests and bundles Android's existing CA certificates. It doesn't install root certificates or run a DNS server.

## First install

You'll need a rooted arm64 Android phone with Magisk, KernelSU or APatch. The module ZIP doesn't include the gateway binary. Neither flashing the module nor rebooting downloads it.

1. **Flash the module and reboot.** Download the versioned `magpie-v*.zip` from the [release page](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest), **not** *Source code (zip)*. [Verify the ZIP](docs/operations.en.md#verify-the-module-zip), then select it under **Modules → Install from storage** without extracting it. To install the optional Quick Settings tile, press volume up when prompted. Reboot the phone to activate the module and its DNS settings.
2. **Install the gateway binary.** If the binary already works, skip to step 3. **For a preview only, use `install.sh plan` below.** On a fresh install with the service stopped, tap **Action** to see the version, source and download size. Tap again within **10 minutes** (the default) to download it. If `install` without `--yes` has just shown you the plan in a terminal, tapping Action may confirm the download immediately.
3. **Start the service and open the panel.** Once the binary is ready, tap Action. Press volume down to move through the menu and volume up to select an item. If the service is stopped, choose **5 · Start**. Once it's running, choose **6 · Open panel**. If the module can't read the volume keys, use the terminal commands below instead of tapping Action again.
4. **Add a provider.** In the panel, sign in to your provider or enter its API credentials, then enable a chat model. Already set up? [Connect your client](#connect-a-client).

<details>
<summary>Phone terminal commands (preview only, no Action button or no volume-key input)</summary>

Check whether the gateway binary is ready:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
```

For `state=ready`, skip to starting the service. For `missing` or `broken`, **preview the download without installing**:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

When you're ready to install or reinstall, run `su -c 'sh /data/adb/modules/magpie/scripts/install.sh install --yes'`. The installer rereads the manifest, checks the file size and SHA-256 hash, and runs the downloaded binary to verify its version before installing it. `--yes` allows it to replace a working binary. Leaving that flag off doesn't make `install` a preview.

Start the service, check its status, then open the panel:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/action.sh panel'
```

Look for `running (PID …)` in the second command's output. The last command opens the verified local panel URL without passing the panel password to the browser.

Once the menu is open, **60 seconds** without a keypress simply closes it. If the binary works but the module can't read key events, Action becomes a toggle: it stops a running service, or starts a stopped one and tries to open the panel. It does nothing if the service state is unknown. To check without toggling the service, use the `magpie.service status` command above.

</details>

## Connect a client

Add an OpenAI-compatible provider in your chat app. Choose the address and API key for **the device running the app**:

| Where the client runs | Base URL (default port) | API key |
| --- | --- | --- |
| Gateway phone | `http://127.0.0.1:3425/v1` | A label such as `magpie-myapp`. On loopback it identifies the client; it isn't a password. |
| Tablet or computer on the same LAN | `http://<phone-LAN-IP>:3425/v1` | The **full value of an enabled gateway key**, not a provider API key or the panel password. |

If the client appends `/v1` automatically, leave it off the Base URL. If you're using only the gateway phone, skip to [testing a chat request](#test-a-chat-request).

### Connect from a tablet or computer

1. On the phone, open the gateway section of Magpie's panel, create a key for the client and check that it's enabled. You can also create one in a phone terminal with `su -c 'magpie gateway-key add tablet'`. `tablet` is just its name. Save the full value when you create it; that's what the client needs.
2. Connect both devices to the same trusted Wi-Fi network, or connect the tablet or computer to the phone's hotspot. If the phone is in local-only mode, choose **1** in the Action menu to switch to LAN API mode.
3. With the service running, open **2 · Connection info**. Check the active listeners: the API should listen beyond loopback, but the panel should listen only on loopback. If the service was stopped when you switched modes, the module only saved the new settings; check again after starting it. Replace `<phone-LAN-IP>` with the phone's address on that network. On a tablet, `127.0.0.1` points to the tablet itself.

> [!WARNING]
> With the defaults, switching to LAN mode binds the API to `0.0.0.0` (all IPv4 interfaces, not just Wi-Fi). HTTP is unencrypted. **Don't forward the API or panel port to the internet.** When you're done, switch back to local-only mode and use menu item **2** to confirm that both ports listen only on loopback.

### Test a chat request

On the device you'll actually use, refresh the model list and select an `id` returned by `GET /v1/models`. For a routing group, use its returned name. Send `hi` and wait for a reply from the model. Opening the panel or listing models doesn't tell you whether your provider credentials work or you have quota left.

For Anthropic, Gemini or command-line clients, see [endpoints and example requests](docs/operations.en.md#verify-a-client-on-the-phone-or-lan).

## Management panel and module status page

To configure providers, models or gateway keys, open **Magpie's management panel**: choose **Action → 6 · Open panel** on the phone. To print only its verified local URL, run `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'` (default: `http://127.0.0.1:3430/`). If it prints nothing, [run the self-check](#troubleshooting) rather than entering a password at a guessed address. If prompted, use a trusted root file viewer on the phone to read `/data/adb/magpie/data/web.key` (default path). This is the **panel password**, not a client API key.

Open **Web** in a host such as KernelSU WebUI or WebUI-X to see the service snapshot on the **module home page**. Tap **Logs** in the bottom bar for recent logs. On hosts with `ksu.exec`, tap **Storage** to check disk usage. Switching tabs keeps the last result until you close or reload the WebUI. The top right shows when the last scan finished successfully. Tap **Refresh** after cleanup or whenever you want new figures. To configure providers, return to **Home** and tap **Verify and enter the management panel**. If your host accepts a custom entry point, `index.html#storage` opens Storage directly and `index.html#status` still opens Home.

The snapshot takes its API address from the configuration. It shows a panel address only if the listener was verified when the snapshot was taken. A snapshot older than five minutes is stale; an unknown state means the process couldn't be verified. Neither means the service has stopped.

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

- **Service controls:** In the Action menu, **3** restarts the service, **4** stops it, **5** starts it, **7** opens storage management and **8** exits the menu. A missing or broken binary file does not prevent stopping a verified old service; an unknown process state blocks toggling and listener changes. In a terminal or Tasker, use the [service commands](docs/operations.en.md#control-the-service-from-a-shell-or-tasker).
- **Quick Settings tile:** When prompted during flashing, press volume up to install or volume down to skip and cancel any pending tile install. A 15-second timeout leaves any earlier request unchanged. Once installed, open the tile app, grant root access and add **Magpie** in Quick Settings. Long-press the tile for its settings, even if the launcher icon is hidden. [Tile guide (Chinese)](tile-app/README.md).
- **Listening addresses and DNS:** Edit `/data/adb/magpie/scripts/magpie.config`, not the [bundled template](scripts/magpie.config). `MAGPIE_ADDR` sets the API address, `MAGPIE_WEB_ADDR` the panel address and `MAGPIE_DNS` the DNS servers. When sharing the API, set the panel explicitly to loopback. A **root shell** executes this file: use only trusted content and keep its permissions at `0600`. Restart the service after changing addresses or DNS. [Configuration guide](docs/operations.en.md#change-listeners-and-runtime-settings).
- **Updates and removal:** Your root manager uses the [update channel](update.json) for the **module**. On supported KernelSU versions, [hot install](docs/operations.en.md#kernelsu-hot-install) replaces the watchdog while keeping the running gateway or your manual stop for this boot. Reboot for a first install, changed or inaccessible CLI or DNS overlays, or an unverified handover. For the **gateway**, check with `su -c 'magpie update check'` and update with `su -c 'magpie update'`. Removing the module normally leaves your data, including providers and keys, in `/data/adb/magpie`. If an older setup stores data under `/data/adb/modules/magpie`, [back it up and migrate it **before** updating or removing the module](docs/operations.en.md#keep-your-data-when-updating-or-removing-the-module).

## Troubleshooting

Run the ten read-only checks on the phone to see how the configured addresses compare with the active listeners:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
```

| Symptom | What to check |
| --- | --- |
| Module installed, but gateway not running | Check the binary with `install.sh status`. On a fresh flash, `missing` is normal; follow [First install](#first-install) to install the binary. If it's ready and the service is stopped, choose **Action → 5** to start it. If startup fails, check `/data/adb/magpie/run/magpie.log`. |
| Phone connects, but tablet times out | Check the phone's LAN IP and API port in the client, then the **active API listener** in `[7/10]`. If the API listens beyond loopback and the tablet still times out, check hotspot isolation and firewall rules. |
| Tablet gets a 401 when listing models | First confirm that the request goes to the phone's API port (default: `3425`). Then check that the gateway key is enabled and the client has its full value, not its name, a masked value or `web.key`. |
| Model list loads, but chat fails | Check the provider login, remaining quota and selected model ID. For a 404, check the protocol and actual request path, especially whether the client added `/v1` twice. |
| DNS connection refused at `[::1]:53` | See which nameservers `[8/10]` finds in `/etc/resolv.conf`. Reboot after a first install or an overlay change to mount the new files. The module doesn't run a DNS server on port 53. |
| Status page or tile is out of date | The module status page shows a snapshot; use the service status command for a live check. For a stale tile, open Quick Settings, then check `[9/10]` for root access and whether the tile app is frozen. |

See the [diagnostics guide](docs/operations.en.md#diagnose-problems-with-the-self-check-and-logs) for more symptoms and log locations. Report provider, model or account issues to [upstream Magpie](https://github.com/yetone/magpie/issues).

When [reporting a module issue](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose), include the device model, Android version, module version, root manager name and version, and redacted self-check output. **Remove API keys, panel passwords and links containing `?k=` before sharing logs or screenshots.**

## Development and contributions

The [boot watchdog](service.sh) monitors the gateway; the [service controller](scripts/magpie.service) starts and stops it. The [installer](scripts/install.sh) downloads the binary. The [status page](webroot/index.html) shows a snapshot; the [Quick Settings tile](tile-app/) lets you start or stop the service.

On Linux, `sh tests/run-all.sh` requires Python 3, a C compiler (`cc`), unzip, flock, a JDK with `keytool`, ShellCheck, Node.js 18+, curl and OpenSSL. The suites contain **1307 assertions total** for shell, **517 JVM cases**, 291 Python tests and 32 WebUI tests. These counts describe the suites; pass results depend on the corresponding run. Host tests do not replace Android device checks. See the [test guide (Chinese)](tests/README.md) for dependencies, fixtures and coverage.

To build the module ZIP, set `MAGPIE_KEYSTORE` and `MAGPIE_KS_PASS` for **your own test signing key**, or put a `magpie-tile.apk` with the expected version and signature in the repository root. A fresh clone includes neither. Run `sh build.sh dist`; see the [tile build guide (Chinese)](tile-app/README.md#构建) and [release verification policy (Chinese)](docs/release-policy.md). Don't commit credentials or distribute a test-signed build as an official release.

Include reproduction steps and a regression test with bug fixes. Keep both languages in sync when editing documentation. [Release history](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [Changelog (Chinese)](CHANGELOG.md) · [Module issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues).

The Android module uses the [MIT license](LICENSE). The [Magpie gateway](https://usemagpie.ai) is distributed separately and belongs to its upstream authors. [DeepSeek](https://github.com/deepseek-ai) helped with early scripts and documentation.

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=Ru1n9527/magpie-magisk&type=Date)](https://star-history.com/#Ru1n9527/magpie-magisk&Date)
