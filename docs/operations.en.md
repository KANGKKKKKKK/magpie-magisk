# Magpie module operations guide

[Back to the user guide](../README_EN.md) · [简体中文](operations.md)

## Storage and removal

The module WebUI opens on Home. Tap the verification button to enter the management panel. Open **Storage** in the bottom bar or use `index.html#storage`. The page shows a loading indicator before scanning. Hosts with `ksu.spawn` scan in the background. Older `ksu.exec` hosts may pause briefly. Switching tabs reuses the scan. Closing or reloading the WebUI starts a new session. The timestamp shows when the last successful scan finished. Tap **Refresh** for new figures, including after cleanup. A failed refresh preserves the last figures and timestamp and disables cleanup and policy changes until a scan succeeds.

Action menu item 7 shows the overview and saves the removal policy. The read-only command `su -c 'sh /data/adb/modules/magpie/action.sh storage report'` reports allocated space in KiB.

- **Overview** covers `/data/adb/magpie` and counts each device and inode pair once. Shared blocks go to the Bun install cache first, then to plugins. Module files under `/data/adb/modules/magpie`, including scripts, the WebUI and tile installer, are measured separately and excluded from the data total.
- **Breakdown** separates the binary from backups and other files in its directory. It also lists the Bun runtime, Astrlink Guard masking model, installed plugins and dependencies, Bun install cache, other caches, usage and history, configuration and assets, gateway and watchdog logs, runtime state and other data. Keep the binary, runtime, active models and plugin dependencies. Avoid deleting settings, records, state or locks manually.
- **Estimated reclaimable space** applies to cleaning `bun/install-cache` alone. Its files may also appear in `plugins/node_modules` through hard links. Both detail rows include those blocks, so avoid adding the rows. `bunShared` covers all blocks with links outside the cache, including the plugin subset `bunPluginShared`. Subtracting `bunShared` from the cache size gives `bunFree`. Multiple links confined to the cache count once. Removing cache entries leaves blocks allocated while an outside link remains. Open files, concurrent writes and filesystem rounding may affect the actual space freed.

Keep all is the default. Saving a policy and installing a module update leave files in place. Review the policy after replacing the binary. Cleanup requires the manager to run `uninstall.sh` and a verified stop.

- **Keep settings, plugins and history** removes `bin/magpie` (including manual installs), its `.bak` and `.rejected` siblings, `install-info.txt` and the entire `data/.cache/magpie` tree under `/data/adb/magpie`.
- **Remove known data** also removes the entire `data/.config/magpie` tree, `scripts/magpie.config`, the `magpie.log` and `watchdog.log` files under `run` and their `.1` archives. Back up first. Files added manually inside these trees are included. Other files, certificates, locks and custom paths remain. Sensitive data may remain elsewhere.

Stop the service through the module before confirming individual cleanup of the Bun install cache, rollback backup, rejected binary or usage history. Dependencies may download again. Removing a backup loses that rollback option. Failed path or process checks and busy locks block cleanup. A filesystem error may leave a partial result.

## Control the service from a shell or Tasker

Run these commands in a terminal on the phone. In Tasker's **Run Shell** action with **Use Root** enabled, enter just the command inside the `su -c` quotes. Client requests do not need root.

```sh
su -c 'sh /data/adb/modules/magpie/action.sh status'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'magpie --version'
```

- `action.sh status` shows the configured addresses separately from the observed listeners; `gateway` shows the configuration only. `lan` shares only the API; `local` returns both the API and the panel to loopback. With the service confirmed stopped, this just saves the settings. If running, the controller may restart it and checks both listeners before reporting that the switch took effect. An unknown process state fails closed without saving settings or restarting.
- For automation, specify `start`, `stop` or `restart` rather than simulating key presses. Check the exit code. Read the output from `magpie.service status`, not just its exit code: `running (PID …)` means running, `stopped` means stopped, and `unknown` (exit code 4) means the state could not be verified, not that the service is stopped.
- `action.sh` without arguments is the manager's **Action** button. With a working binary, volume down selects the next item and volume up runs it; 60 seconds of inactivity just closes the menu. If key events can't be read at all, the button toggles the service instead: it stops a running service, or starts a stopped one and tries to open the panel. It does neither when the state is unknown. If the binary file is missing or broken but an old `serve` instance is verified running, the menu or an explicit `stop` can still stop it; starting or restarting requires repairing the binary first.
- `action.sh panel` opens the panel in an external browser; `magpie.service panel-url` prints only a verified loopback URL with no password. If it prints nothing, check the listener before entering credentials anywhere.
- `/system/bin/magpie` runs the upstream CLI with `HOME`, `MAGPIE_HOME`, the configured `MAGPIE_ADDR`, and the CA bundle and Android Bun when available. If another command has the same name, call `/data/adb/modules/magpie/scripts/magpie-cli.sh` directly instead of overwriting it.

Use `stop`, not a process kill, to keep the service down. `run/.user_stopped` records your manual stop intent for this boot; the watchdog restarts a crashed service but respects this marker. Normally it starts again on the next boot. An old marker without a boot ID, or an unreadable boot ID, conservatively keeps the service stopped. An explicit `start` can clear this intent if there are no active or unverifiable concurrent stop requests.

`run/.stop-request.PID` is a temporary concurrent stop request, distinct from `.user_stopped`. New requests atomically publish a `v1` identity record containing the boot ID, PID and starttime; controller scans reclaim only requests proven stale. If a legacy empty request has no identity and its PID is still alive, the controller cannot establish whether it is the same instance: it keeps the request, warns and refuses to start. Upgrading does not automatically clear every historical request. Check the request record and process identity first; do not bulk-delete stop markers or lock files.

**Tile and older managers.** A tile timeout means the state is unknown, not that the root operation was cancelled. Check the service status before tapping again. The launcher icon preference is stored at `/data/adb/magpie/.tile_launcher_state` regardless of the gateway data path. The legacy flag is used only when the new record is absent. See [Hide the launcher icon](../tile-app/README.md#隐藏桌面图标) (Chinese). An explicitly requested tile installation that fails during flashing gets a separate boot attempt, with up to two retries after waits of 30 and 120 seconds. It doesn't delay the gateway. The [legacy ZIP installer](../META-INF/com/google/android/update-binary) asks for Magisk 20.4+; this is distinct from Action button support and is not a device test matrix.

## Verify the module ZIP

Open the entry under [releases](https://github.com/KANGKKKKKKK/magpie-magisk/releases) for the **same tag** as the ZIP you plan to flash. Download that version's `magpie-v*.zip`, `SHA256SUMS` and `provenance.sigstore.json`. Before flashing, run `sha256sum -c SHA256SUMS` in the download directory, then follow that release's `gh attestation verify` command to check the ZIP against the expected tag, commit and signing workflow.

The APK signature covers the tile, not the root scripts in the ZIP. Don't assume the manager verifies the entire ZIP. See [release verification](release-policy.md#用户侧验真) (Chinese).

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

## KernelSU hot install

When upgrading from the enabled official v1.4.7 module or reinstalling with the same new watchdog entry, KernelSU can take over monitoring during this boot if it supports [hot install](https://kernelsu.org/guide/module.html#hot-install). Wait for service operations and status refreshes to finish. The installer checks boot completion, the old entry, persistent configuration, runtime paths, staged scripts against the ZIP and unchanged partition overlays.

- **Running gateway.** The installer verifies a single `serve` instance, ownership of both API and Web listeners, and the configured `--web` argument. The handover keeps its PID and start time. A valid stop record from a previous boot does not block a running gateway from being handed over. Above 5 MiB, a watchdog poll copies the log to `.1` and truncates the original in place so the gateway keeps appending to `magpie.log`. Writes during the copy and truncate window can be lost.
- **Manual stop.** The update requires and preserves a `run/.user_stopped` record that matches the current boot ID exactly. Missing or unverifiable records require a reboot. The startup task samples the actual process and fills in a missing `webroot/status.json` asynchronously without waiting five polls. If the process is still running despite a stop request, the snapshot shows it.
- **Reboot required.** Reboot for first installs, Magisk, APatch, unsupported KernelSU versions, a disabled or pending module, an unrecognized old entry, uncertain startup conditions, changes to the CLI wrapper or generated DNS file, and changes requiring boot stages or new mounts. Hot install retains earlier mounts. The installer compares both module trees with `/system/bin/magpie` and `/system/etc/resolv.conf` as seen by init. Missing, unreadable or different files prevent a hot install. Make sure a metamodule that mounts partition files is enabled. If a later DNS edit still shows the old servers after a service restart, reboot the phone.

KernelSU's default installer clears the old `disable` and `remove` flags even when hot install is skipped. If you want to keep the module disabled or marked for removal, check your choice again in the manager before rebooting.

**Verify the handover.** Run these commands before and after the update. For a running gateway, the PID and kernel start time in clock ticks should match. After a manual stop, expect `stopped` both times and `running=false` in the new snapshot. In this case `doctor.sh` reports the installed but inactive service as an error by design.

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c '. /data/adb/modules/magpie/scripts/lib.sh && p=$(magpie_listener_pid) && magpie_pid_starttime "$p"'
```

Use the second command only for a running gateway in the default directory. For a custom path, load your persistent configuration first in the same root shell. Check whether the manager skipped the request. Confirm the version, panel snapshot and `run/watchdog.log`. For a running gateway, also run `su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'`. A sleeping old watchdog exits when it wakes and finds a different module directory. Only the latest generation should continue polling across successive updates.

**Recovery.** After replacing the directory, KernelSU waits up to 30 seconds for the hook. A missing, failed or timed-out hook leaves the new directory in place and the manager may still report success. If the snapshot or monitoring is missing, check `sh -n /data/adb/magpie/scripts/magpie.config`, the `run` directory, logs, lock files and package integrity. Repair the paths or reinstall a verified complete package as needed, then reboot the phone to restore monitoring. Leave the locks in place and avoid launching `service.sh` manually. Restarting the gateway alone cannot restore an exited watchdog. A normal reboot ends a manual stop for this boot.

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

### Restore startup after an interrupted uninstall

The uninstaller first creates `.uninstalling` in the module directory so the gateway and watchdog cannot restart during cleanup. Remove this marker **only if the uninstall was interrupted, the manager is no longer going to remove the module, and the module is still installed and enabled**. Leave other stop markers and lock files alone.

```sh
su -c 'rm /data/adb/modules/magpie/.uninstalling'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
```

Removing the marker only unlocks startup. `start` brings the gateway up immediately, but does not recreate a watchdog that has already exited. To restore monitoring too, reboot after removing the marker so the manager runs `service.sh` at boot. Do not launch a second watchdog by hand.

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

For listener or DNS changes, run `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service restart'`. **The polling interval is different:** the watchdog reads it at boot or during a hot handover. Restarting the gateway doesn't reload it. Reboot the phone after changing it; don't launch a second watchdog by hand.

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

- **Longer waits after repeated crashes:** Watchdog backoff reaches at most 600 seconds; waiting alone does not prove stability. It resets only after the same PID + starttime remains verified for `3 * WATCH_INTERVAL` of monotonic time (90 seconds by default). An unknown state breaks the healthy observation window; a confirmed manual stop clears the recovery sequence. Check logs and process state rather than starting another watchdog or deleting markers to force a start.
- **The phone works but a second device can't connect:** `[2/10]` checks socket ownership; `[7/10]` compares the actual API and panel listeners with their settings. `unknown` doesn't mean local-only, and a non-loopback listener doesn't prove the phone is reachable. Check its current IP, ports, network isolation and firewall. Don't use `0.0.0.0` or the other device's own loopback as the destination.
- **The panel won't open:** `[4/10]` verifies the loopback listener and checks whether a browser can handle the URL without opening it. It checks for the password file without reading or sending the password. Use `panel-url`; if ownership can't be confirmed (for example, due to SELinux restrictions), don't sign in on an unverified page.
- **The API answers but chat fails:** For 401 check that the gateway key is enabled and complete. For 404 inspect the final request path. For a model error, check the catalog ID and key permissions. If the list works but chat fails, check provider sign-in, quota, model capabilities and the gateway's request log.
- **A native channel reports a refusal on `[::1]:53`:** Read the nameservers that `[8/10]` finds in the active `/etc/resolv.conf`. If they differ from your settings, compare that file yourself with `run/resolv.conf` in the data directory. The module supplies `system/etc/resolv.conf`; it doesn't start a server on port 53. Reboot after the first install or an overlay change to mount the new files. For later DNS changes, reboot if a service restart still leaves the old nameservers in use.
- **HTTPS certificate errors:** At `[6/10]`, inspect `data/certs/ca-bundle.crt`. Service startup and CLI invocations check a fingerprint of the Android system and Conscrypt APEX CA directories. A missing bundle or changed fingerprint triggers a rebuild; a failed rebuild keeps the old bundle. Check the system trust store, device clock and logs rather than disabling TLS verification.

In the module directory, `webroot/status.json` is a credential-free snapshot and `webroot/lastlog.txt` a best-effort redacted log tail, both mode `0600`. The snapshot's `running` field is `true` (running), `false` (stopped) or `null` (unverifiable). WebUI still accepts old boolean snapshots and clears old PID and address displays for unknown state; doctor also reports unknown rather than treating a failed read as stopped. A new snapshot is normally written about every 2½ minutes at the default interval. A sample older than five minutes, an unknown timestamp or a failed read isn't current status. A longer watchdog interval can make a healthy service's snapshot appear stale. Review logs and screenshots before sharing: remove keys, panel passwords, URLs containing `?k=`, and private addresses.
