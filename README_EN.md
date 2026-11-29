<p align="center"><img src="docs/readme/flight-mark.png" width="276" alt="The Magpie bird where the routes meet"></p>
<h1 align="center">Magpie for Android</h1>
<p align="center">Connect your chat apps to one address on your phone. Let Magpie talk to your AI providers.</p>
<p align="center"><strong><a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest">Download the module ZIP</a></strong> · <a href="#from-zip-to-first-reply">Quick start</a> · <a href="#inside-magpie">Panel tour</a> · <a href="docs/operations.en.md">Operations</a> · <a href="README.md">简体中文</a></p>

[Magpie](https://github.com/yetone/magpie) routes model requests. This **Android root module** starts the gateway at boot, restarts it after a crash and respects a manual stop for that boot. Your apps use the local API; provider accounts and models are configured in Magpie’s management panel.

<p align="center"><a href="docs/readme/screens/privacy-light.jpg"><img src="docs/readme/views/privacy-flow.webp" width="720" alt="Magpie’s privacy dashboard: traffic flows from the Eta client through Magpie on the phone to several providers"></a><br><em>The privacy dashboard traces traffic from client to provider. Select any screenshot in this guide to open the full capture.</em></p>

## From ZIP to first reply

### Before you install

You need a **rooted arm64 Android phone**, a module-capable root manager, working `flock` (system or BusyBox), and a provider with a chat model. Back up the phone and know how to disable a module before flashing. **The ZIP contains Android service scripts, a status page and an optional tile—not the gateway binary, models, accounts or API credit.**

<details>
<summary>Device coverage: Android 14 / HyperOS 2.0, arm64, Magisk 31.1</summary>

That is the recorded device-check environment. KernelSU and APatch have integration paths but no verified end-to-end device workflows. Android 10 hardware and the complete v1.4.0 flash, reboot, upgrade and uninstall cycle have not been tested. The [Android 10 minimum](tile-app/AndroidManifest.xml) applies to the optional Quick Settings tile APK, not the gateway.

</details>

### First install

1. **Flash and reboot.** In [Releases → Assets](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest), get the versioned ZIP (e.g. `magpie-v1.4.0.zip`), not *Source code (zip)*. [Verify it](docs/operations.en.md#verify-the-module-zip), then choose **Modules → Install from storage**. Leave the ZIP packed. Reboot to activate the module and its DNS overlay.
2. **Install the gateway.** Flashing and booting don’t download it. Press **Action** to see the version, source and size; press again within **10 minutes** to accept. The installer verifies size, SHA-256 and executable version. Skip this step if the binary already works.
3. **Start it and open the panel.** Open **Action** again: **volume down** moves, **volume up** selects. If stopped, choose **5 · Start**. Once running, choose **6 · Open panel**. If the verified panel asks for a password, read `/data/adb/magpie/data/web.key` privately on the phone with a trusted root file viewer.
4. **Add a provider.** In [Providers (供应商)](#which-panel-do-i-need), configure your provider, sign in or enter its credentials if required, and enable a chat model.

<details>
<summary>No Action button or readable volume keys? Use a terminal instead.</summary>

Magisk introduced [module actions in v28.0](https://github.com/topjohnwu/Magisk/releases/tag/v28.0). If volume keys can’t be read, Action **toggles** a ready service; don’t press it just to check status. After reboot, enter a root shell (`su`) on the phone and run:

```sh
module=/data/adb/modules/magpie
cd "$module" || exit 1
sh scripts/install.sh status
```

For `state=ready`, skip the download. For `missing` or `broken`, `sh scripts/install.sh plan` shows the plan without installing. If you accept it, `sh scripts/install.sh install --yes` installs from the current manifest and can replace a working binary. Plain `install` is not preview-only: it shares the button’s confirmation window.

In the **same root shell**, start the service, look for `running (PID …)` and open the panel:

```sh
ctl=scripts/magpie.service
sh "$ctl" start
sh "$ctl" status
sh action.sh panel
```

</details>

### Connect a client

On the **same phone**, add an **OpenAI-compatible** provider in your chat app. No root or LAN mode is needed for the client.

- **Base URL:** `http://127.0.0.1:3425/v1` with the default port. Leave off `/v1` if the app adds it.
- **API key:** use a label such as `magpie-myapp`. It identifies a loopback client; it is not authentication. Don’t enter your provider key or panel password here.
- **Model:** refresh the catalog and select an exact `id` returned by `GET /v1/models`. A routing group uses its returned group name.

Send `hi`. **A reply from the model is the end-to-end check.** A running process, an open panel or a model list alone doesn’t test your provider credentials or quota. For Anthropic, Gemini or a terminal client, see [protocol endpoints and request examples](docs/operations.en.md#verify-a-client-on-the-phone-or-lan).

<details>
<summary>Optional: connect a tablet or computer on your LAN</summary>

1. Create an enabled **gateway key** in Magpie’s panel, or use `su -c 'magpie gateway-key add tablet'` on the phone. Save the full value privately; the name is up to you.
2. Join the same trusted Wi-Fi or phone hotspot. On the phone, choose **Action → 1** to switch to LAN, then **2** to inspect the actual listeners. With the defaults, the **API** listens on `0.0.0.0` (all IPv4 interfaces, not just Wi-Fi); the **panel stays on loopback**.
3. In the other device’s client, replace `127.0.0.1` with the **phone’s LAN IP**, use the full gateway key, and send a message. HTTP is unencrypted: don’t forward either port to the internet. When finished, switch back to local mode and verify **both** listeners are on loopback. Saving a setting doesn’t prove the sockets changed.

</details>

## Inside Magpie

### Which panel do I need?

**Management panel (P1) — configure providers, models and gateway keys.** Action → **6** opens a verified address in your browser. The default is `http://127.0.0.1:3430/`, not the client API on port 3425. You can also [print the verified panel address](docs/operations.en.md#control-the-service-from-a-shell-or-tasker). If none is returned, run the [self-check](#troubleshooting) instead of signing in at a guessed address. **The panel password (`web.key`) is never a client API key.**

<p><a href="docs/readme/screens/general.png"><picture><source media="(max-width: 540px)" srcset="docs/readme/views/general-nav.webp"><img src="docs/readme/screens/general.png" width="680" alt="Management panel navigation with Providers, Routes, Route Groups and Gateway beside General settings"></picture></a><br><em>Settings → General. The sidebar leads to Providers and Routes. “Gateway mode” changes the panel layout, not LAN access.</em></p>

**To check the Android service, use the module status page (P2).** Open it in a module WebUI host such as KernelSU WebUI or WebUI-X. It shows a status snapshot, listener information and a log tail, not providers or keys. A host with `ksu.exec` may open P1 after verifying its listener; use `#status` to stay on P2. A snapshot older than five minutes is stale, not proof of a stopped gateway.

### See what was masked

With [local masking](https://usemagpie.ai/docs/masking) enabled, text that matches a **Mask** rule is replaced before the request leaves the phone. Corresponding placeholders in a reply can be restored locally. Unmatched text, images and file data still go to the provider; text inside a screenshot is not masked.

<p><a href="docs/readme/screens/privacy-dark.jpg"><img src="docs/readme/views/privacy-requests.webp" width="442" alt="Dark privacy view with masking categories and individual Eta requests showing matches"></a><br><em>The opening diagram shows the overall flow; the request list shows which calls had matches.</em></p>

### Share MCP tools with another app

In **Library → MCP servers**, enable the [MCP router](https://usemagpie.ai/docs/mcp-router). For another app on the phone, paste the hub address into its **Streamable HTTP MCP server** settings, not its model Base URL. For another device, use the phone’s LAN IP and a gateway key with appropriate limits: an unrestricted key can also invoke tools that run as programs on the phone. MCP is optional for chat.

<p><a href="docs/readme/screens/mcp-light.jpg"><img src="docs/readme/views/mcp-address.webp" width="350" align="top" alt="Light MCP router with the server and tool counts and the local hub address"></a> <a href="docs/readme/screens/mcp-dark.jpg"><img src="docs/readme/views/mcp-servers.webp" width="350" align="top" alt="Dark MCP library: one server is unreachable and another reports available tools"></a></p>

*Light: the address a client connects to. Dark: the status of the servers behind that address. The listed servers and counts belong to this setup; they aren’t bundled with the module.*

## Daily use and configuration

**Update the right component.** Magpie’s **Settings → About** shows the running gateway’s version and update channel. From a root terminal, `magpie update check` checks the gateway and `magpie update` updates it. The **Android module** updates separately through your root manager’s [module update channel](update.json).

<p><a href="docs/readme/screens/about-dark.jpg"><img src="docs/readme/views/update-channel.webp" width="620" alt="Magpie About settings with the daily gateway channel selected between the other two channels"></a><br><em>The channel selector belongs to the gateway. It does not choose a module ZIP.</em></p>

- **Start or stop:** Action **3 / 4 / 5** restarts, stops or starts the service. For the optional [Quick Settings tile (中文)](tile-app/README.md), opt in with volume up during flashing, open the tile app to grant root, then add **Magpie** in the tile editor. Long-press it to reopen settings.
- **Change listeners or DNS:** the module supplies DNS settings and a CA bundle from Android’s existing system certificates; it doesn’t run a DNS server or install a root certificate. Edit the [persistent settings](docs/operations.en.md#change-listeners-and-runtime-settings), not the [bundled template](scripts/magpie.config).
- **Update, roll back or migrate:** normal removal keeps `/data/adb/magpie`. If an old install keeps data inside `/data/adb/modules/magpie`, [back up and migrate it **before** updating or removing](docs/operations.en.md#keep-your-data-when-updating-or-removing-the-module). Restoring a [previous gateway binary](docs/operations.en.md#install-or-roll-back-the-gateway-binary) is separate from restoring data.

## Troubleshooting

Run the ten-part read-only self-check on the phone:

```sh
su -c 'cd /data/adb/modules &&
  sh magpie/scripts/doctor.sh'
```

| What you see | Where to look first |
| --- | --- |
| Installed, but stopped | Check `install.sh status`; a fresh flash has no gateway binary. If ready, choose Action → 5. |
| Phone works, tablet fails | Check the actual API listener in `[7/10]` and the phone’s LAN IP. A 401 calls for the full, enabled gateway key. |
| Models appear, chat fails | Check the catalog ID, provider sign-in and quota. For a 404, check the protocol and a doubled `/v1`. |
| DNS errors or stale status | `[8/10]` checks DNS. Check service status directly for an old snapshot; `[9/10]` checks the optional tile. |

[Diagnostics and log locations](docs/operations.en.md#diagnose-problems-with-the-self-check-and-logs) · [Report a module issue](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose) · [Provider, model or account issues → upstream](https://github.com/yetone/magpie/issues). Include the module version, device, Android and root-manager versions, and redacted self-check output. **Remove keys, panel passwords and `?k=` links from logs and screenshots.**

## Development and contributions

[Operations guide](docs/operations.en.md) · [Release history](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [Changelog (中文)](CHANGELOG.md) · [Module issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues) · [![CI on main](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml)

<details>
<summary>Source map, host checks and local builds</summary>

Start with the [boot watchdog](service.sh), [service controller](scripts/magpie.service) and [binary installer](scripts/install.sh). The [status page](webroot/index.html) and [tile](tile-app/) are separate interfaces. Include a regression test with a bug fix and update both languages for documentation changes.

On Linux, `sh tests/run-all.sh` exercises **801 assertions total** in Shell, **453 JVM cases**, 155 Python tests and 13 WebUI tests. These are host checks, not device compatibility results. The [test guide (中文)](tests/README.md) lists the tools and fixtures.

For `sh build.sh dist`, use your own test signing key or a matching pre-signed tile APK; neither comes with a clean clone. See the [tile build guide (中文)](tile-app/README.md#构建) and [release verification policy (中文)](docs/release-policy.md). Never commit credentials or present a test build as an official release.

</details>

The Android module is [MIT licensed](LICENSE). The separately distributed [Magpie gateway](https://usemagpie.ai) belongs to its upstream authors. [DeepSeek](https://github.com/deepseek-ai) assisted with earlier scripts and documentation.
