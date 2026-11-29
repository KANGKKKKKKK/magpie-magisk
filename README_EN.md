# <img src="tile-app/res/mipmap-xxxhdpi/ic_launcher.png" width="40" height="40" alt="Magpie tile icon"> Magpie for Android

**English** · [简体中文](README.md)

[![Release](https://img.shields.io/github/v/release/KANGKKKKKKK/magpie-magisk?style=flat-square&label=release)](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest) [![CI](https://img.shields.io/github/actions/workflow/status/KANGKKKKKKK/magpie-magisk/ci.yml?branch=main&style=flat-square&label=ci)](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml) [![License](https://img.shields.io/github/license/KANGKKKKKKK/magpie-magisk?style=flat-square)](LICENSE) [![Android arm64](https://img.shields.io/badge/platform-Android%20%7C%20arm64-3DDC84?style=flat-square)](#before-you-install) [![Root module](https://img.shields.io/badge/type-Root%20module-6C5CE7?style=flat-square)](#before-you-install)

[Magpie](https://github.com/yetone/magpie) gives your chat apps one address for the AI providers you use. This root module runs that gateway on an Android phone: configure a provider once in Magpie, then connect a client on the phone or, if you choose, on your tablet or computer.

**[Download the module](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest)** · [First install](#first-install) · [Connect a client](#connect-a-client) · [Screenshots](#magpie-screenshots) · [Troubleshooting](#troubleshooting) · [Operations guide](docs/operations.en.md)

- **Leave the terminal closed.** The module starts Magpie at boot and restarts it after an unexpected exit. Stop it yourself and it stays stopped for that boot.
- **Keep the gateway on the phone.** Both the API and the management panel start on loopback. The LAN switch shares the API only; the panel stays local.
- **Use Android's networking resources.** The module supplies DNS settings and a CA bundle from the device's system certificates for the gateway's Go networking code. It doesn't install a new root certificate or run a DNS server.

## Before you install

You need a rooted **arm64 Android phone** and a root manager that can install modules. Have a backup and know how to disable a module if the phone fails to boot. The ZIP contains the service scripts, module status page and optional Quick Settings tile. **It does not contain the Magpie gateway binary, models, accounts or API credit.**

| Component | Requirements and test coverage |
| --- | --- |
| Phone and manager | The project's recorded device checks used **Android 14 / HyperOS 2.0, arm64, Magisk 31.1**. KernelSU and APatch have integration paths, but their full device workflows have not been verified. The installer does not fetch arm32 or x86 builds. |
| Manager controls | Magisk's **Action** button requires [`action.sh` support (v28.0)](https://github.com/topjohnwu/Magisk/releases/tag/v28.0). No button? Use the terminal commands below. Installation and service control need working `flock` from the system or the root manager's BusyBox. |
| Optional tile | The [tile APK](tile-app/AndroidManifest.xml) requires Android 10 (API 29) or newer. That is the APK's minimum, **not** a tested Android version range for the gateway. You don't have to install it. |

Android 10 and the complete v1.4.0 on-device install, reboot, upgrade and uninstall cycle have not been tested. Host tests and a working status check are not substitutes for those checks.

## First install

1. **Flash the module, then reboot the phone.** In [Releases → Assets](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest), download the versioned ZIP (for v1.4.0: `magpie-v1.4.0.zip`), **not** GitHub's *Source code (zip)*. In the manager, choose **Modules → Install from storage** and select the ZIP without unpacking it. Flashing doesn't download the gateway. The reboot activates the module and its DNS overlay. [How to verify the ZIP](docs/operations.en.md#install-or-roll-back-the-gateway-binary).
2. **Install the gateway binary.** Open the module's **Action** button. On a fresh install it shows the version, source and download size. Tap it again within **10 minutes** to accept. If a working binary is already present, skip the download. The installer checks the file's size, SHA-256 and reported version before replacing anything.
3. **Start the service and open Magpie.** In the Action menu, **volume down** moves and **volume up** selects. If the service is stopped, choose **5 · Start**; then choose **6 · Open panel**. If key events are unavailable, use the terminal commands below. A successful binary installation doesn't itself mean the service is running.
4. **Add your provider.** In Magpie's own panel, sign in to a provider you use or add its API credentials, then enable a chat model. If your provider is already configured, go straight to [connecting a client](#connect-a-client).

<details>
<summary>No Action button or readable volume keys? Use a terminal on the phone.</summary>

Check the installed binary:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
```

If it reports `state=ready`, skip straight to starting the service. For `missing` or `broken`, **preview without installing**:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

If you accept the download, run `su -c 'sh /data/adb/modules/magpie/scripts/install.sh install --yes'`. This fetches the current manifest and can replace a working binary. Plain `install` is **not** a preview-only command: the terminal and Action button share the same confirmation window.

Once the binary is ready:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/action.sh panel'
```

Look for `running (PID …)`. The last command asks the browser to open a verified local panel address without passing it a password. If volume keys can't be read, pressing Action with a working binary **toggles** the service; use explicit commands instead of pressing it to check status.

</details>

## Connect a client

**On the same phone**, add an OpenAI-compatible provider in your chat app. Use the following values with the module's default ports:

| Client field | Value |
| --- | --- |
| Base URL | `http://127.0.0.1:3425/v1` (omit `/v1` if the client appends it) |
| API key | `magpie-myapp` works as a local client label. Loopback access does not rely on this label for authentication. |
| Model | Refresh the catalog and select an actual `id` from `GET /v1/models`. For a routing group, use its name as returned. |

Send `hi` and look for **a reply from the model**. A running process, an open panel or even a list of models does not test the provider's credentials and quota. For Anthropic, Gemini or a shell-based client, see [endpoints and working request examples](docs/operations.en.md#verify-a-client-on-the-phone-or-lan).

**From a tablet or computer:** create an enabled **gateway key** in Magpie first, or run `su -c 'magpie gateway-key add tablet'` on the phone and save the full key privately. Connect both devices to the same trusted Wi-Fi or phone hotspot. In Action, choose **1 · Switch gateway** to select LAN, then **2 · Connection info** to check the actual listeners. Use the **phone's LAN IP** instead of `127.0.0.1` in the client URL and the full gateway key you created, regardless of its name.

> [!WARNING]
> From the default settings, the LAN switch binds the API to `0.0.0.0` (all IPv4 interfaces), not just the current Wi-Fi. Traffic uses HTTP; don't forward these ports to the internet. When finished, switch back to local mode and verify that **both** listeners are on loopback. A saved setting isn't proof that a listener changed.

## Which panel do I need?

**Magpie's management panel (P1)** is where you configure providers, models and gateway keys. **Action → 6** opens it in an external browser. To obtain the verified address without opening the browser, run `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'`. The default is `http://127.0.0.1:3430/`. If no URL is returned, run the self-check; don't enter credentials at a guessed address. If the verified panel asks for its password, use a trusted root file viewer on the phone to read `/data/adb/magpie/data/web.key` (default path). **This is not the client's API key.**

**The module status page (P2)** shows service and listener information and a log tail, not provider settings or keys. It needs a module WebUI host, such as KernelSU WebUI or WebUI-X. A host with `ksu.exec` can open P1 directly after checking the listener; `#status` keeps it on P2. A snapshot older than five minutes is marked stale, not treated as proof the gateway stopped.

<p><a href="docs/panel.png"><img src="docs/previews/status.png" width="268" alt="Module status page (P2): service status and API connection information"></a></p>

*An excerpt from an earlier module status page (P2). Select it for the old full screenshot; the current status page does not display keys. Magpie's own interface is shown separately below.*

## Magpie screenshots

These six screenshots of Magpie's management panel show general settings, local masking, the MCP library and gateway updates in one place. Previews keep the entire capture; **select an image to view it at its original size**. The versions, providers, server counts and statistics belong to the captured setup, not to bundled module content or a claim about the latest release.

### General settings

<p align="center"><a href="docs/screenshots/general.png"><img src="docs/screenshots/previews/general.webp" width="760" alt="Magpie General settings: Providers, Routes, Route Groups and Gateway in the sidebar, with theme, accent color and gateway mode controls"></a></p>

*Wide-screen navigation and appearance settings. Gateway mode changes which panel pages are shown; it is not the module's LAN switch.*

### Local masking · light and dark

<p align="center">
<a href="docs/screenshots/privacy-light.jpg"><img src="docs/screenshots/previews/privacy-light.webp" width="300" alt="Light privacy dashboard: traffic from a client through Magpie to providers, followed by individual masking records"></a>
<a href="docs/screenshots/privacy-dark.jpg"><img src="docs/screenshots/previews/privacy-dark.webp" width="300" alt="Dark privacy dashboard: masking statistics, traffic flow and request filters in the same layout as the light view"></a>
</p>

*Light first, then dark. With [local masking](https://usemagpie.ai/docs/masking) enabled, review matches and request flow. Unmatched text, images and file data still go to the provider.*

### MCP router and library · light and dark

<p align="center">
<a href="docs/screenshots/mcp-light.jpg"><img src="docs/screenshots/previews/mcp-light.webp" width="300" alt="Light MCP library: the hub address, on-demand tools and code mode, followed by configured servers"></a>
<a href="docs/screenshots/mcp-dark.jpg"><img src="docs/screenshots/previews/mcp-dark.webp" width="300" alt="Dark MCP library: the router toggle, server connection status and available tool counts"></a>
</p>

*Configure the [MCP router](https://usemagpie.ai/docs/mcp-router) under Library → MCP servers. Its address goes in the client's Streamable HTTP MCP settings, not the model Base URL. Add your own servers; they are not included with the module.*

### About and updates

<p align="center"><a href="docs/screenshots/about-dark.jpg"><img src="docs/screenshots/previews/about-dark.webp" width="300" alt="Magpie About settings: gateway version, automatic updates, release channel, download mirror and update source"></a></p>

*These controls update the Magpie gateway and choose its channel. Update the Android module ZIP separately through your root manager.*

## Daily use and configuration

- **Service controls:** Action **3** restarts, **4** stops, **5** starts and **7** exits. For scripts or Tasker, use the [explicit shell commands](docs/operations.en.md#control-the-service-from-a-shell-or-tasker).
- **Quick Settings:** During flashing, volume up opts in; volume down skips and cancels an earlier pending install. A 15-second timeout makes no new request. If you opt in, open the tile app to grant root, then add **Magpie** in the Quick Settings editor. Long-press the tile to reopen its settings, even if you hid its launcher icon. [Tile details (Chinese)](tile-app/README.md).
- **Listen addresses and DNS:** Edit the persistent `/data/adb/magpie/scripts/magpie.config`, not the module's [bundled defaults](scripts/magpie.config). `MAGPIE_ADDR` controls the API, `MAGPIE_WEB_ADDR` the panel and `MAGPIE_DNS` the gateway's DNS servers. Keep the panel explicitly on loopback when sharing the API. This is a **root shell file**: keep it trusted and mode `0600`. Restart the service to apply listener or DNS changes. [All settings and when to reboot](docs/operations.en.md#change-listeners-and-runtime-settings).
- **Updates and removal:** Update the **module** through the manager's [update channel](update.json); for the **gateway** use `su -c 'magpie update check'` or `su -c 'magpie update'`. Removing the module through the manager normally preserves `/data/adb/magpie`, including your providers and keys. If an old setup stores data under `/data/adb/modules/magpie`, [back it up and migrate it **before** updating or removing](docs/operations.en.md#keep-your-data-when-updating-or-removing-the-module).

## Troubleshooting

Start with the ten-part, read-only self-check. It distinguishes what is configured from what is actually listening:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
```

| Symptom | First thing to check |
| --- | --- |
| Module installed, gateway stopped | Check `install.sh status`. A missing binary is expected after a fresh flash. If it is ready, use **Action → 5** and inspect `/data/adb/magpie/run/magpie.log`. |
| Phone works, tablet times out or gets 401 | Check `[7/10]` for the **actual** API listener and use the phone's LAN IP. For 401, use a full enabled **gateway key**, not `web.key` or a masked value. |
| Models are listed, but chat fails | Check provider sign-in, available quota and the exact catalog ID. For 404, check you haven't doubled `/v1` or used the wrong protocol. |
| DNS errors mentioning `[::1]:53` | Read the nameservers shown in `[8/10]` for the active `/etc/resolv.conf`. Reboot after flashing; the module doesn't run a DNS server on port 53. |
| Stale status page or tile | P2 is a snapshot; read the service status directly. For a tile, expand Quick Settings, then check `[9/10]` for root access or a frozen app. |

[More diagnostics and log locations](docs/operations.en.md#diagnose-problems-with-the-self-check-and-logs). For a module problem, [open an issue](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose) with the module version, Android version, device, root manager/version and redacted self-check output. **Remove API keys, panel passwords and `?k=` links from logs and screenshots.** Report provider, model or account problems to [upstream Magpie](https://github.com/yetone/magpie/issues).

## Development and contributions

Start with the [boot watchdog](service.sh) and [service controller](scripts/magpie.service). The [binary installer](scripts/install.sh) handles first-time downloads; the [module status page](webroot/index.html) and [tile](tile-app/) are separate interfaces to the running service.

On Linux, use Python 3, a JDK with `keytool`, ShellCheck, Node.js 18+, curl and OpenSSL, then run `sh tests/run-all.sh`. The Shell suites cover **801 assertions total**. The same command runs **453 JVM cases**, 155 Python tests and 13 WebUI tests; these are not device compatibility results. See the [test guide (Chinese)](tests/README.md) for tools, fixtures and coverage.

To build a module ZIP, run `sh build.sh dist` with `MAGPIE_KEYSTORE` and `MAGPIE_KS_PASS` set for your **own** test key, or supply a matching pre-signed `magpie-tile.apk` at the repository root. A clean clone includes neither. See the [tile build guide (Chinese)](tile-app/README.md#构建) and [release verification policy (Chinese)](docs/release-policy.md). Never commit credentials or distribute a test-signed build as an official release.

For a bug fix, include the reproduction steps and a regression test; for a documentation change, keep both language versions in sync. [Release history](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [Changelog (Chinese)](CHANGELOG.md) · [Module issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues).

The module is [MIT licensed](LICENSE). The separately distributed [Magpie gateway](https://usemagpie.ai) belongs to its upstream authors. Earlier script and documentation work was assisted by [DeepSeek](https://github.com/deepseek-ai).
