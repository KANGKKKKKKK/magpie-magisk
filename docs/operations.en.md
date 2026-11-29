# Magpie module operations guide

[Back to the user guide](../README_EN.md) · [简体中文](operations.md)

## Control the service from a shell or Tasker

Run these commands in a terminal on the phone. In Tasker's **Run Shell** action with **Use Root** enabled, enter just the command inside the `su -c` quotes. Client requests do not need root.

```sh
su -c 'sh /data/adb/modules/magpie/action.sh status'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'
su -c 'magpie --version'
```

- `action.sh status` shows the configured addresses separately from the observed listeners; `gateway` shows the configuration only. `lan` shares only the API; `local` returns both the API and the panel to loopback. With the service stopped, this just saves the settings. If running, the controller may restart it and checks both listeners before reporting that the switch took effect.
- For automation, specify `start`, `stop` or `restart` rather than simulating key presses. Check the exit code. To tell whether the service is running, read the `running (PID …)` or `stopped` output from `magpie.service status` rather than just its exit code.
- `action.sh` without arguments is the manager's **Action** button. With a working binary, volume down selects the next item and volume up runs it; 60 seconds of inactivity just closes the menu. If key events can't be read at all, the button toggles the service instead: it stops a running service, or starts a stopped one and tries to open the panel.
- `action.sh panel` opens the panel in an external browser; `magpie.service panel-url` prints only a verified loopback URL with no password. If it prints nothing, check the listener before entering credentials anywhere.
- `/system/bin/magpie` runs the upstream CLI with `HOME`, `MAGPIE_HOME`, the configured `MAGPIE_ADDR`, and the CA bundle and Android Bun when available. If another command has the same name, call `/data/adb/modules/magpie/scripts/magpie-cli.sh` directly instead of overwriting it.

Use `stop`, not a process kill, to keep the service down. `run/.user_stopped` records your choice for this boot; the watchdog restarts a crashed service but respects a manual stop. Normally it starts again on the next boot. An old marker without a boot ID, or an unreadable boot ID, leaves the service stopped until an explicit `start`.

**Tile and older managers.** A tile timeout means the state is unknown, not that the root operation was cancelled. Check the service status before tapping again. With a custom data path, the hide-launcher flag still lives at `/data/adb/magpie/run/.tile_launcher_hidden`. An explicitly requested tile installation that fails during flashing gets a separate boot attempt, with up to two retries after waits of 30 and 120 seconds. It doesn't delay the gateway. The [legacy ZIP installer](../META-INF/com/google/android/update-binary) asks for Magisk 20.4+; this is distinct from Action button support and is not a device test matrix.

## Install or roll back the gateway binary

The module ZIP contains no gateway binary. The module doesn't download or upgrade it during flashing or boot. First distinguish what's on the phone from what's available upstream:

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

`status` checks locally and reports `ready`, `missing` or `broken`. `check` compares versions online; `plan` reads the manifest and shows the source, version, download size and install location. Neither downloads the binary. Use `plan` for a preview even if you already tapped Action. The button and terminal share a pending confirmation, and installation fetches the manifest again; the preview does not pin a version or digest.

- **First install or repair:** With a missing or broken binary, tap **Action** or run `install.sh install` to review the plan, then repeat within the confirmation window to download. A working binary is left alone by default. `install --yes` skips confirmation and explicitly allows redeployment from the current manifest.
- **Routine updates:** `su -c 'magpie update check'` checks the gateway version; `su -c 'magpie update'` uses its own updater. The root manager updates the module separately using the repository's [`update.json`](../update.json) and `versionCode`.
- **Restore a known working binary:** The installer refreshes `bin/magpie.bak` only when replacing a usable binary. If that backup exists, `stop` the service with the controller and confirm it is stopped. Run `su -c 'sh /data/adb/modules/magpie/scripts/install.sh rollback'`; on success, `start` and test again. This restores the binary, not a snapshot of accounts, settings or usage.

**What authenticates the binary?** The installer takes `magpie-cli-android-arm64` from the [upstream manifest](https://usemagpie.ai/api/latest), trying the vendor download URL before the GitHub fallback. It prefers a trusted `curl`. Without curl, `app_process` runs a Java downloader from the bundled tile APK using Android's system CAs; the tile app need not be installed. Both paths verify certificates, and downloads and redirects must stay on HTTPS. There is no BusyBox wget fallback.

The file must match the manifest's byte count and SHA-256. The installer also runs the candidate's `--version`: it must succeed and match the declared version before an atomic replacement. A failed preflight leaves the previous binary in place and may leave `bin/magpie.rejected` for inspection. If the final path check or the write to `install-info.txt` fails, the installer attempts to restore the previous binary and record. If verification keeps failing, stop and check the source. The digest and version come from the same HTTPS manifest; **this is not independent upstream GPG signature verification**.

### Verify the module ZIP

Get the ZIP, `SHA256SUMS` and `provenance.sigstore.json` from the same [module release](https://github.com/KANGKKKKKKK/magpie-magisk/releases). Before flashing, run `sha256sum -c SHA256SUMS`, then use that release's `gh attestation verify` command to check the ZIP against the expected tag, commit and signing workflow. The APK signature covers the tile, not the root scripts in the ZIP. Don't assume the manager verifies the entire ZIP. See the [release policy](release-policy.md) (Chinese).

## Keep your data when updating or removing the module

| Default location | What belongs here |
| --- | --- |
| `/data/adb/modules/magpie/` | Replaceable module files: `action.sh`, `service.sh`, `scripts/`, `system/` and `webroot/`. |
| `/data/adb/magpie/` | Persistent storage: `bin/magpie`, user settings in `scripts/magpie.config`, and the `install-info.txt` record. `.install.pending` marks a pending confirmation. |
| `/data/adb/magpie/data/` | The gateway's HOME, including providers, accounts and usage. `web.key` holds the panel password; the gateway manages its API keys in `.config/magpie/caller-keys.json`. Don't edit the key file by hand, and protect backups. |
| `/data/adb/magpie/run/` | Logs, `magpie.pid`, stop markers and locks. A `lan.url` file, if present, doesn't prove the address is listening or reachable. |

Updating or removing the module through the manager normally leaves persistent data outside the module tree alone. The uninstall script aborts cleanup if it can't confirm the service has stopped; it cannot prevent the manager from deleting its own module directory.

**Migrate old layouts first.** The installer only deploys or rolls back within `/data/adb/magpie` or its subdirectories and rejects paths through symlinks. If `magpie_path` still points at `/data/adb/modules/magpie` or a directory inside it, `install.sh status` can inspect that installation. For other unsupported paths, don't rely on the installer or menu to stop the service.

1. With the old configuration still active, run `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service stop'`, then confirm with the same script's `status`. Don't update or remove the module yet.
2. Back up the binary, user settings and `data/` (including hidden files) somewhere private. Move them to a supported persistent location, preserving ownership and permissions. Don't overwrite the new module with an old module tree or restore old PIDs, stop markers or locks as data.
3. Check the [config file location](#change-listeners-and-runtime-settings) and `magpie_path`, then reboot so the service and watchdog both use the new location. Keep the old copy until `install.sh status` reports `ready` and [your client gets a reply](#verify-a-client-on-the-phone-or-lan). The module doesn't migrate data automatically.

Installation and service control use separate kernel `flock` locks. If an operation holds a lock, wait for it to finish. If `flock` itself is missing, check the root manager's BusyBox and the module's `scripts/lib.sh`. `.install.flock`, `run/.service.flock` and `run/.stop-intent.flock` are reusable files: their presence doesn't mean they're held. Don't delete them to release a lock.

## Change listeners and runtime settings

Edit `/data/adb/magpie/scripts/magpie.config`, not the template in the module. In the default layout, boot creates this file only if it's missing. Without an explicit `MAGPIE_CONF`, scripts prefer this fixed user path and fall back to the module template; changing `magpie_path` doesn't relocate the lookup.

The config is sourced by a root shell. Keep it at `0600` and use only trusted contents. Check its syntax with `su -c 'sh -n /data/adb/magpie/scripts/magpie.config'`. A syntax error triggers a warning and loopback defaults; an invalid port is a different error and prevents startup.

| Setting | Default | When to change it |
| --- | --- | --- |
| `magpie_path` | `/data/adb/magpie` | Location of the binary, data and logs. Leave it alone for port or DNS changes. |
| `MAGPIE_ADDR` | `127.0.0.1:3425` | API listener, in `host:port` form. Use distinct ports for API and panel: decimal 1–65535, no leading zeros. Bracket IPv6, e.g. `[::1]:3425`. |
| `MAGPIE_WEB_ADDR` | `127.0.0.1:3430` | Management panel. An empty value inherits the API host on port 3430; keep an explicit loopback address when sharing the API. |
| `MAGPIE_DNS` | `223.5.5.5 119.29.29.29 8.8.8.8` | Space-separated DNS servers. Invalid entries are logged and skipped. If every address you supply is invalid, the old resolver file stays in place. |
| `MAGPIE_ICON` | `1` | Set to `0` for text if the manager displays boxes instead of status icons. |
| `MAGPIE_WATCH_INTERVAL` | `30` seconds | Watchdog polling interval; use a positive number of whole seconds. Repeated startup failures trigger backoff up to 10 minutes. |

For listener or DNS changes, run `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service restart'`. **The polling interval is different:** the watchdog reads it once when `service.sh` starts at boot. Restarting the gateway doesn't reload it. Reboot the phone after changing it; don't launch a second watchdog by hand.

For a one-off installer override, put the assignments before `sh …/install.sh plan` and review the result:

- `MAGPIE_CONF` selects an existing, trusted config file. `MAGPIE_MANIFEST_URL` / `MAGPIE_ASSET_KEY` select another HTTPS manifest or asset. A different manifest is a different source of trust; use only a mirror you have vetted.
- `MAGPIE_DL` is an absolute path to a trusted curl. `MAGPIE_TLS_CA_BUNDLE` selects a PEM bundle for curl; it does not change the Java downloader's trust store or the running gateway's.
- `MAGPIE_DL_TIMEOUT` / `MAGPIE_DL_STALL` set the total and connection/stall timeouts per transfer (1800 / 60 seconds by default). `MAGPIE_CONFIRM_WINDOW` sets the time allowed for the second confirmation (default 600 seconds).

## Verify a client on the phone or LAN

Configure a provider and enable a chat model in Magpie's own panel. **Test from the device that will actually use the gateway.** Use the client's model refresh, select one returned `id`, send `hi` and read the model's reply. No curl or jq is required. An open panel or even a successful model list doesn't test the upstream provider.

| Client location | OpenAI base URL (default port) | API key field |
| --- | --- | --- |
| On the phone | `http://127.0.0.1:3425/v1` | Loopback accepts a label such as `magpie-example`. It identifies the client; it doesn't secure local access. |
| Tablet or computer | `http://<phone-LAN-IP>:3425/v1` | The full, enabled gateway key. A placeholder, masked value, provider key or panel password won't work. |

1. For LAN access, create a gateway key in Magpie's panel or run `su -c 'magpie gateway-key add tablet'`. Save the full key privately at creation; `gateway-key list` masks it. If you lose it, use `magpie gateway-key rotate <id>` and update the clients that used the old key.
2. Join a trusted Wi-Fi network or the phone's hotspot. **On the gateway phone**, share the API and inspect both listeners:

   ```sh
   su -c 'sh /data/adb/modules/magpie/action.sh lan'
   su -c 'sh /data/adb/modules/magpie/action.sh status'
   ```

   From the defaults, this binds the API to all IPv4 interfaces, not only Wi-Fi. The panel should remain on loopback. HTTP is unencrypted; don't forward the ports to the internet. When finished, run `su -c 'sh /data/adb/modules/magpie/action.sh local'` on the phone, then check `status` again.

Optional shell check (curl 7.76+). First list the chat model IDs, one per line. For a routing group, the group name itself is the ID.

```sh
BASE_URL='http://127.0.0.1:3425/v1'
API_KEY='magpie-example'  # Local client label only
# For LAN use the next two lines instead. Replace the example IP, then enter the full key at the Bash prompt (no echo):
# BASE_URL='http://192.168.1.20:3425/v1'
# read -rs -p 'Gateway key: ' API_KEY; printf '\n'
curl -q --noproxy '*' --fail-with-body -sS --connect-timeout 5 --max-time 30 \
  -H @- "$BASE_URL/models?format=text" <<EOF
Authorization: Bearer $API_KEY
EOF
```

Then, in the same terminal, replace `<model-id>` with an actual ID from the result, not a display name. This request calls the model and may consume quota.

```sh
curl -q --noproxy '*' --fail-with-body -sS --connect-timeout 5 --max-time 120 \
  -H @- -H 'Content-Type: application/json' \
  -d '{"model":"<model-id>","messages":[{"role":"user","content":"hi"}]}' \
  "$BASE_URL/chat/completions" <<EOF
Authorization: Bearer $API_KEY
EOF
```

If the client adds `/v1` itself, don't add it twice. OpenAI requests must land at `/v1/chat/completions` or `/v1/responses`. Anthropic and Gemini clients usually take the gateway **root URL** and call `/v1/messages` and `/v1beta/models/{model}:generateContent`, respectively. See the [upstream integration guide](https://github.com/yetone/magpie/blob/main/docs/integrating.md) and check how your client joins paths.

## Diagnose problems with the self-check and logs

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
su -c 'tail -n 40 /data/adb/magpie/run/magpie.log'
su -c 'tail -n 40 /data/adb/magpie/run/watchdog.log'
```

`doctor.sh` runs ten read-only checks. It doesn't change the config or call a model. Check `[3/10]` sends a credential-free HTTP probe only when it can verify the gateway's loopback listener and curl is available. Look in `magpie.log` for startup and request errors; `watchdog.log` records boot, recovery attempts and backoff, not every poll. Logs rotate above 5 MiB, with one `.1` generation each.

- **The phone works but a second device can't connect:** `[2/10]` checks socket ownership; `[7/10]` compares the actual API and panel listeners with their settings. `unknown` doesn't mean local-only, and a non-loopback listener doesn't prove the phone is reachable. Check its current IP, ports, network isolation and firewall. Don't use `0.0.0.0` or the other device's own loopback as the destination.
- **The panel won't open:** `[4/10]` checks whether the password file exists without sending the password. Use `panel-url`; if ownership can't be confirmed (for example, due to SELinux restrictions), don't sign in on an unverified page.
- **The API answers but chat fails:** For 401 check that the gateway key is enabled and complete. For 404 inspect the final request path. For a model error, check the catalog ID and key permissions. If the list works but chat fails, check provider sign-in, quota, model capabilities and the gateway's request log.
- **A native channel reports a refusal on `[::1]:53`:** Read the nameservers that `[8/10]` finds in the active `/etc/resolv.conf`. If they differ from your settings, compare that file yourself with `run/resolv.conf` in the data directory. The module supplies `system/etc/resolv.conf`; it doesn't start a server on port 53. Reboot after installing or updating the module to mount the overlay. For later DNS changes, reboot if a service restart still leaves the old nameservers in use.
- **HTTPS certificate errors:** At `[6/10]`, inspect `data/certs/ca-bundle.crt`. Service startup and CLI invocations check a fingerprint of the Android system and Conscrypt APEX CA directories. A missing bundle or changed fingerprint triggers a rebuild; a failed rebuild keeps the old bundle. Check the system trust store, device clock and logs rather than disabling TLS verification.

In the module directory, `webroot/status.json` is a credential-free snapshot and `webroot/lastlog.txt` a best-effort redacted log tail, both mode `0600`. A new snapshot is normally written about every 2½ minutes at the default interval. A sample older than five minutes, an unknown timestamp or a failed read isn't current status. A longer watchdog interval can make a healthy service's snapshot appear stale. Review logs and screenshots before sharing: remove keys, panel passwords, URLs containing `?k=`, and private addresses.

For the current distinction between the management panel and the module status page, see [Which panel do I need?](../README_EN.md#which-panel-do-i-need). **Historical references only:** management panel ([detail](previews/management.png) · [full capture](panel-magpie.jpg)); module status page ([detail](previews/status.png) · [full capture](panel.png)). The current status page does not offer the key controls visible in the old capture.
