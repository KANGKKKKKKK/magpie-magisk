# Magpie 模块运维手册

[返回使用指南](../README.md) · [English](operations.en.md)

## 存储与卸载

模块 WebUI 默认打开首页，只有点击「核验并进入本体面板」才会进入管理面板。点底部「存储」或用 `index.html#storage` 直达。首次进入先显示「正在统计存储占用…」，支持 `ksu.spawn` 的宿主在后台扫描，只有 `ksu.exec` 的旧宿主可能短暂停顿。切页返回复用同一次扫描，关闭或重载页面后，下一次进入存储页会重新统计。右上角「更新于」显示最近一次成功统计的时间。点「刷新」重新扫描。刷新失败会保留上次的数字和时间，暂停清理和策略操作，直到刷新成功。清理成功后请手动刷新。

「执行」菜单第 7 项可查看概览和设置卸载策略。只读命令 `su -c 'sh /data/adb/modules/magpie/action.sh storage report'` 按 KiB 报告已分配空间。

- **概览**只统计 `/data/adb/magpie`，同一设备上的同一 inode 只计一次。共享块优先计入 Bun 安装缓存，再计入插件。`/data/adb/modules/magpie` 下的脚本、WebUI、磁贴安装包等单独统计，不计入数据总量。
- **文件构成**分开列出网关本体和同目录的备份等文件、Bun 运行环境、Astrlink Guard 脱敏模型、插件及依赖、Bun 安装缓存和其他缓存。其余明细包括用量和历史记录、配置与资源、网关和看门狗日志、运行状态及其他数据。请保留本体、运行环境、使用中的模型和插件依赖。不要手动删除配置、记录、状态或锁文件。
- **预计可释放**只估算单独清理 `bun/install-cache` 的效果。插件 `plugins/node_modules` 和安装缓存可能通过硬链接共用文件，两边的明细都含这部分，不能直接相加。`bunShared` 包含所有在缓存外仍有链接的块，`bunPluginShared` 是其中与插件共享的部分。`bunFree` 等于缓存占用减去 `bunShared`。只在缓存内部重复链接的文件计一次。缓存外还有链接时，删除缓存目录项不会释放这些块。文件仍被打开、并发写入和文件系统取整都会影响实际释放量。

默认全部保留。选择其他策略需要确认，保存时不会删除文件。覆盖安装模块不会执行卸载策略。更换本体后请重新核对选择。管理器实际运行 `uninstall.sh` 并确认停服后才尝试清理。

- **保留配置、插件和记录**会删除默认目录 `/data/adb/magpie` 下的 `bin/magpie`（含手动安装）、`.bak` 和 `.rejected` 两个同名前缀文件、`install-info.txt` 和整个 `data/.cache/magpie`。
- **删除已知数据**还会删除整个 `data/.config/magpie`、`scripts/magpie.config`、`run` 内的 `magpie.log`、`watchdog.log` 和各自的 `.1` 归档。请先备份。上述目录内手动放入的文件也会删除。目录外的其他文件、证书、锁文件及自定义路径保留。此操作不保证清除所有敏感数据。

单项清理需要先通过模块停止服务，再确认删除 Bun 安装缓存、回退备份、被拒绝的文件或用量记录之一。清理缓存后可能重新下载依赖。删除备份会失去该回退版本。路径或进程核验失败、锁被占用时，请保留数据并核对状态。清理中途发生文件系统错误可能只完成一部分。

## 用终端或 Tasker 控制服务

在手机终端运行以下命令。Tasker 的「运行 Shell」若已勾选「使用 Root」，只填 `su -c` 引号内的命令。客户端发请求不需要 root。

```sh
su -c 'sh /data/adb/modules/magpie/action.sh status'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'magpie --version'
```

- `action.sh status` 把地址的**配置值**和**实际监听**分开显示；`gateway` 只查配置。`lan` 只开放 API，`local` 把 API 和面板都切回回环。服务确认停止时只保存配置，运行时则按需重启并核验两个监听；进程状态未知时失败关闭，不保存配置或重启。
- 自动化请指定 `start`、`stop` 或 `restart`，不用模拟按键；检查退出码。若要判断服务是否运行，读 `magpie.service status` 的输出，不能只看退出码：`running (PID …)` 表示运行中，`stopped` 表示已停止；`unknown`（退出码 4）表示无法核验，不等于已停止。
- 不带参数的 `action.sh` 等同于管理器的「执行」。本体可用时，音量下换项、音量上执行，60 秒不按键只退出。若根本读不到按键事件，则退回一键启停：运行中会停止，停止时会启动并尝试打开面板，状态未知时不执行。磁盘本体缺失或损坏但已核验旧 `serve` 仍在运行时，仍可经菜单或显式 `stop` 停止；启动和重启须先修复本体。
- `action.sh panel` 用外部浏览器打开面板；`magpie.service panel-url` 只输出经核验、不含密码的回环地址。没有输出时先查监听，不要在猜测的地址输入密码。
- `/system/bin/magpie` 调用上游 CLI，补上 `HOME`、`MAGPIE_HOME`、配置的 `MAGPIE_ADDR` 以及可用的 CA 包和 Android Bun。遇到同名命令冲突，直接调用 `/data/adb/modules/magpie/scripts/magpie-cli.sh`，不要覆盖其他工具。

要让服务保持停止，请用 `stop` 而不是杀进程。`run/.user_stopped` 记录本次开机的手动停止意图；看门狗会拉起意外退出的服务，但尊重这个标记。正常情况下下次开机会再启动；旧标记无开机 ID 或 ID 不可读时会保守地保持停止。在没有活动或未知的并发停止请求时，显式 `start` 可解除这个意图。

`run/.stop-request.PID` 则是暂存的并发停止请求，不是 `.user_stopped`。新请求原子发布含 boot ID、PID、starttime 的 `v1` 身份记录；控制器扫描时只回收已确认陈旧的请求。遗留无身份的空请求若对应 PID 仍活着，无法判断是否同一实例，仍保留、告警并拒绝启动；升级不会自动清除全部历史请求。遇到告警，先核对请求记录与进程身份，不要批量删除停止标记或锁文件。

**磁贴和旧管理器。** 磁贴查询超时只表示状态未知，不等于 root 操作已被取消；先查服务状态，不要重复点按。桌面图标偏好固定保存在 `/data/adb/magpie/.tile_launcher_state`，不随自定义网关目录变化；旧标记只在新记录不存在时使用。见[隐藏桌面图标](../tile-app/README.md#隐藏桌面图标)。刷入时已明确选装但未装成的磁贴，会在开机后独立尝试；失败后分别再等 30 秒、120 秒，最多三次，不阻塞网关。[旧版 ZIP 安装入口](../META-INF/com/google/android/update-binary) 提示需要 Magisk 20.4+，这和「执行」按钮的版本要求不同，也不表示其间各版本都做过真机验证。

## 校验模块 ZIP

在 [releases](https://github.com/KANGKKKKKKK/magpie-magisk/releases) 打开与待刷 ZIP **同一 tag** 的发布条目，下载对应的 `magpie-v*.zip`、`SHA256SUMS` 和 `provenance.sigstore.json`。刷入前，在下载目录运行 `sha256sum -c SHA256SUMS`，再按该版本发布说明中的 `gh attestation verify` 命令核验 ZIP 的 tag、提交和签名工作流。

磁贴 APK 的签名不覆盖 ZIP 中的 root 脚本；不要假定管理器会代验整包。详见[发布策略：用户侧验真](release-policy.md#用户侧验真)。

## 安装或回退网关本体

模块 ZIP 不含本体，刷入或开机时模块不会自动下载或升级它。先分清「本地有什么」和「上游准备提供什么」：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

`status` 在本机检查，返回 `ready`、`missing` 或 `broken`；`check` 联网对照版本，`plan` 读取清单并列出来源、版本、大小与安装位置，两者都不下载本体。即使刚在管理器点过「执行」，只想预览仍用 `plan`。终端和按钮共用待确认标记；真正安装时会重新取清单，预览不会锁定版本或摘要。

- **首次安装或修复：** 本体缺失或损坏时，点「执行」或运行 `install.sh install`，先看方案，在确认窗口内再执行一次才下载。已有可用本体时默认不覆盖；`install --yes` 跳过确认，也明确允许按当前清单重新部署。
- **常规更新：** `su -c 'magpie update check'` 查本体版本，`su -c 'magpie update'` 交给本体更新。模块本身由管理器根据仓库的 [`update.json`](../update.json) 和 `versionCode` 更新；两条渠道互不替代。
- **取回上一份可用本体：** 安装器替换可用旧版本时，才更新 `bin/magpie.bak`。有该备份时，先用控制器 `stop` 确认停服，运行 `su -c 'sh /data/adb/modules/magpie/scripts/install.sh rollback'`；成功后 `start` 并复测。回退的是二进制，不是账号、配置或使用记录的快照。

**本体的信任来源。** 安装器从[上游清单](https://usemagpie.ai/api/latest) 取 `magpie-cli-android-arm64`，先试清单里的厂商下载地址，再试 GitHub。优先用可信的 `curl`；没有时由 `app_process` 运行模块内磁贴 APK 里的 Java 下载器，使用系统 CA，不必安装磁贴 App。两条路径都校验证书，下载及跳转只接受 HTTPS，不退回 BusyBox wget。

文件大小和 SHA-256 必须与清单一致；还会实际运行候选的 `--version`，退出成功且版本相符才原子替换。预检失败不动旧本体，可能留下 `bin/magpie.rejected`。正式路径复检或写 `install-info.txt` 失败会尝试恢复替换前的文件和记录。反复校验不符就停下核对来源，不要跳过校验。摘要和版本来自同一 HTTPS 清单，**不是独立的上游 GPG 签名验证**。

## KernelSU 热更新

从已启用的 v1.4.7 正式版升级，或再次安装使用同一新版看门狗入口的模块时，支持 [Hot install](https://kernelsu.org/guide/module.html#hot-install) 的 KernelSU 可以在本次开机内接管巡检。安装器只在系统已完成启动、旧入口可识别、持久配置和运行目录正常、新脚本与 ZIP 一致且分区覆盖不变时请求接管。请等启停操作完成后再更新，避免在状态刷新进行中同时更新。

- **网关在运行时**，检查唯一的 `serve` 实例、API 与 Web 两个监听的归属，以及 `--web` 参数与配置是否一致。接管保留 PID 和启动时间。正常运行时，上一次开机遗留的有效停服记录不会阻止接管。运行日志超过 5 MiB 时，巡检先复制到 `.1`，再原地清空，网关继续写 `magpie.log`。复制与清空之间的少量并发写入可能丢失。
- **已手动停止时**，仅接受与本次开机 ID 完全一致的 `run/.user_stopped`，并保留它。标记缺失或无法核验时走重启更新。新入口异步检查进程并补写缺失的 `webroot/status.json`，无须等五轮。标记只代表停止意图，进程若仍在运行，快照会反映实际状态。
- **仍需重启手机时**，包括首装、Magisk、APatch、不支持该接口的 KernelSU、旧模块禁用或待更新、旧入口未识别、启动条件不明、CLI 包装器或生成的 DNS 文件有变化，以及依赖开机阶段或重新挂载的改动。热安装保留旧挂载。安装器会比对新旧模块和 init 可见的 `/system/bin/magpie`、`/system/etc/resolv.conf`。文件缺失、不可读或内容不同都会跳过热安装。请确认已启用支持分区挂载的元模块。后续若改了 DNS，重启服务后仍见旧值，请重启手机。

KernelSU 默认安装器在更新时会清除旧模块的 `disable` 和 `remove` 标记。即使跳过热安装，如果还想保持禁用或移除，请在重启前再次确认管理器中的选择。

**如何确认接管。** 在更新前后各运行一次以下命令。进程运行时，两次输出的 PID 和内核启动时刻（时钟滴答数）应一致。手动停服时应两次都显示 `stopped`，新快照应为 `running=false`。这种情况下 `doctor.sh` 对已安装但没有运行的服务报错是预期行为。

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c '. /data/adb/modules/magpie/scripts/lib.sh && p=$(magpie_listener_pid) && magpie_pid_starttime "$p"'
```

第二条仅在本体使用默认目录且正在运行时使用。指定过其他目录时，请先在同一个 root shell 中加载你的持久配置。再看管理器是否跳过请求，核对版本、面板快照和 `run/watchdog.log`，运行中可用 `su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'` 复核。旧守护可能还在休眠，唤醒发现模块目录变更后会退出。连续更新时应只有最新一代继续巡检。

**失败恢复。** KernelSU 换目录后最多等待入口脚本 30 秒。此时脚本失败、缺失或超时都不会自动还原旧目录，管理器仍可能显示安装成功。若快照缺失或守护没有接管，先用 `sh -n /data/adb/magpie/scripts/magpie.config` 检查配置，核对 `run`、日志、锁文件和模块包完整性。按需修复路径或重新安装已校验的完整包，再重启手机恢复巡检。不要删除锁、手动再运行 `service.sh` 或用重启网关代替重启手机。正常重启会结束本次开机的手动停止状态。

## 在更新或移除模块前保留数据

| 默认位置 | 这里放什么 |
| --- | --- |
| `/data/adb/modules/magpie/` | 管理器可替换的模块目录：`action.sh`、`service.sh`、`scripts/`、`system/` 和 `webroot/`。 |
| `/data/adb/magpie/` | 持久目录：`bin/magpie`、用户配置 `scripts/magpie.config`、安装记录 `install-info.txt`。`.install.pending` 表示待二次确认。 |
| `/data/adb/magpie/data/` | 本体的 HOME：供应商、账号、用量等。`web.key` 是面板密码；`.config/magpie/caller-keys.json` 由本体管理网关 key，不要手改。备份也要保密。 |
| `/data/adb/magpie/run/` | 日志、`magpie.pid`、停止标记和锁。即使有 `lan.url`，它也不能证明那个地址正在监听或可达。 |

正常更新或从管理器移除模块，默认保留模块树外的持久数据。卸载脚本若不能确认服务停净，会中止清理；这不能阻止管理器删除自己的模块目录。

**旧布局要先迁移。** 安装器只向 `/data/adb/magpie` 或其子目录部署、回退，拒绝经过符号链接的路径。若 `magpie_path` 指向旧的 `/data/adb/modules/magpie` 或其子目录，`install.sh status` 仍可检查；其他不支持的旧路径不要依赖安装器或菜单来停服。

1. 在旧配置仍生效时，用 `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service stop'` 停服，再用同一脚本的 `status` 确认。此时先不要更新或移除模块。
2. 私下备份本体、用户配置、`data/`（含隐藏文件），再迁到受支持的持久目录，保留属主和权限。不要整棵复制模块目录来覆盖新版本，也不要把旧 PID、停止标记或锁当作数据恢复。
3. 检查[配置文件的位置](#修改监听地址与运行参数)和 `magpie_path`，重启手机，让服务和看门狗都使用新位置。确认 `install.sh status` 为 `ready` 且[客户端收到回复](#验证本机或局域网客户端)后，再处置旧副本。模块不会自动迁移数据。

安装和启停分别使用内核 `flock`。遇到占用先等前一个操作结束；若提示缺少 `flock`，检查 Root 管理器的 BusyBox 和模块的 `scripts/lib.sh`。`.install.flock`、`run/.service.flock` 和 `run/.stop-intent.flock` 是可复用的锁文件，存在不等于忙，不要删文件来「解锁」。

### 卸载中止后恢复启动

卸载脚本先写入模块目录的 `.uninstalling`，避免清理期间服务或看门狗重新启动。**仅当卸载已中止、管理器不再准备移除模块，且模块仍保留并启用时**，才删除这个标记。不要清理其他停止标记或锁文件。

```sh
su -c 'rm /data/adb/modules/magpie/.uninstalling'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
```

删除标记只解除启动限制。第二条 `start` 命令可以立即拉起网关，但不会重新创建已退出的看门狗。要一并恢复巡检，可在删标记后重启设备，让管理器在开机时运行 `service.sh`；不要手动再开一个看门狗。

## 修改监听地址与运行参数

编辑 `/data/adb/magpie/scripts/magpie.config`，不要改模块里的模板。默认布局下，开机会从模板补齐缺失的用户配置，不覆盖已有文件。未指定 `MAGPIE_CONF` 时先读固定的用户路径，找不到才用模块模板；改 `magpie_path` 不会移动这个查找位置。

配置会作为 root shell 代码加载，只用可信内容并保留 `0600` 权限。可用 `su -c 'sh -n /data/adb/magpie/scripts/magpie.config'` 检查语法；语法出错会提示并使用默认值（仅回环），非法端口则会拒绝启动。

| 配置项 | 默认值 | 使用要点 |
| --- | --- | --- |
| `magpie_path` | `/data/adb/magpie` | 本体、数据和日志所在目录；只改端口或 DNS 时不要动它。 |
| `MAGPIE_ADDR` | `127.0.0.1:3425` | API 监听，格式为 `主机:端口`。两项监听须用不同端口，写十进制 1–65535、无前导零；IPv6 写成 `[::1]:3425`。 |
| `MAGPIE_WEB_ADDR` | `127.0.0.1:3430` | 管理面板。留空会继承 API 主机并用 3430 端口；共享 API 时请显式保留回环地址。 |
| `MAGPIE_DNS` | `223.5.5.5 119.29.29.29 8.8.8.8` | 以空格分隔；错误项会记日志并跳过。若填的地址全部无效，就保留原有 DNS 文件。 |
| `MAGPIE_ICON` | `1` | 管理器里状态图标显示为方框时，用 `0` 改为文字。 |
| `MAGPIE_WATCH_INTERVAL` | `30` 秒 | 看门狗巡检间隔，建议填正整数秒。连续启动失败会退避，最长 10 分钟。 |

改监听或 DNS 后运行 `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service restart'`。**巡检间隔例外**：看门狗在开机或热更新接管时读取一次；重启网关不会重读它。修改后重启手机，不要手动再开一个看门狗。

安装器也接受临时覆盖：把赋值放在 `sh …/install.sh plan` 前，先核对方案。

- `MAGPIE_CONF`：指定一份已存在且可信的配置；`MAGPIE_MANIFEST_URL` / `MAGPIE_ASSET_KEY`：换 HTTPS 清单或资产名。换清单意味着改信该来源，不要用未经审核的镜像。
- `MAGPIE_DL`：可信 curl 的绝对路径；`MAGPIE_TLS_CA_BUNDLE`：指定供 curl 校验的 PEM 包，不影响 Java 下载器或网关本身。
- `MAGPIE_DL_TIMEOUT` / `MAGPIE_DL_STALL`：每次下载的总时限 / 连接或停滞时限（默认 1800 / 60 秒）；`MAGPIE_CONFIRM_WINDOW`：两次确认的窗口（默认 600 秒）。

## 验证本机或局域网客户端

先在 Magpie 本体面板配置供应商并启用聊天模型。**在实际要用的那台设备上**验证，可直接用客户端的「获取模型」：选择返回的一个 `id`，发 `hi` 并收到模型回复。不需要安装 curl 或 jq。能打开面板、甚至能列出模型，都不能证明供应商调用成功。

| 客户端位置 | OpenAI Base URL（默认端口） | API Key 填什么 |
| --- | --- | --- |
| 手机本机 | `http://127.0.0.1:3425/v1` | 回环接受任意标识，如 `magpie-example`；它用于区分客户端，不是本机访问控制。 |
| 平板或电脑 | `http://<手机局域网IP>:3425/v1` | 已启用的完整网关 key，不能用示意值、掩码、供应商密钥或面板密码。 |

1. 局域网用的 key 在本体面板创建，也可用 `su -c 'magpie gateway-key add tablet'`。创建时私下保存完整值；`gateway-key list` 只显示掩码。丢失时用 `magpie gateway-key rotate <id>` 轮换，再更新原来用这把 key 的客户端。
2. 连接同一可信 Wi-Fi 或手机热点。**在运行网关的手机上**开放 API，然后核对两个监听：

   ```sh
   su -c 'sh /data/adb/modules/magpie/action.sh lan'
   su -c 'sh /data/adb/modules/magpie/action.sh status'
   ```

   从默认配置切换时，API 会监听全部 IPv4 接口，不只当前 Wi-Fi；面板应仍为回环。HTTP 不加密，不要向公网转发。用完在手机上运行 `su -c 'sh /data/adb/modules/magpie/action.sh local'`，再用 `status` 核验。

可选的终端验证（curl 7.76+）。第一步取聊天模型 ID，每行一个；路由组直接用返回的组名。

```sh
BASE_URL='http://127.0.0.1:3425/v1'
API_KEY='magpie-example'  # 仅供本机标识
# 局域网改用下面两行；替换示例 IP，在 Bash 提示时输入完整 key（不会回显）：
# BASE_URL='http://192.168.1.20:3425/v1'
# read -rs -p 'Gateway key: ' API_KEY; printf '\n'
curl -q --noproxy '*' --fail-with-body -sS --connect-timeout 5 --max-time 30 \
  -H @- "$BASE_URL/models?format=text" <<EOF
Authorization: Bearer $API_KEY
EOF
```

第二步仍在同一终端，把 `<model-id>` 换成刚才返回的 ID，不用显示名称。这是一次真实调用，可能消耗额度。

```sh
curl -q --noproxy '*' --fail-with-body -sS --connect-timeout 5 --max-time 120 \
  -H @- -H 'Content-Type: application/json' \
  -d '{"model":"<model-id>","messages":[{"role":"user","content":"hi"}]}' \
  "$BASE_URL/chat/completions" <<EOF
Authorization: Bearer $API_KEY
EOF
```

若客户端自动补 `/v1`，就不要再填一次。OpenAI 的最终路径为 `/v1/chat/completions` 或 `/v1/responses`；Anthropic 和 Gemini 通常填网关**根地址**，分别请求 `/v1/messages` 和 `/v1beta/models/{model}:generateContent`。以[上游接入指南](https://github.com/yetone/magpie/blob/main/docs/integrating.md)和客户端拼接规则为准。

## 用自检和日志定位故障

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
su -c 'tail -n 40 /data/adb/magpie/run/magpie.log'
su -c 'tail -n 40 /data/adb/magpie/run/watchdog.log'
```

`doctor.sh` 做十项只读检查，不改配置、不调模型。`[3/10]` 只在能核验网关回环监听且有 curl 时做无凭据的 HTTP 探测。`magpie.log` 看启动与请求错误，`watchdog.log` 看开机、拉起和退避；后者不会每轮都写。日志超过 5 MiB 轮转为 `.1`，各保留一份。

- **反复崩溃后等待变长：** 看门狗退避最长 600 秒，不把等待本身当作稳定运行。只有同一 PID + starttime 连续核验达到 `3 * WATCH_INTERVAL` 的单调时间（默认 90 秒）才复位；`unknown` 中断健康观察，已确认用户停止会清除本轮恢复序列。先查日志与进程状态，不要另开看门狗或删除标记来催启动。
- **手机正常，另一台设备连不上：** `[2/10]` 看端口归属，`[7/10]` 比对 API 和面板的实际监听。`unknown` 不等于已收回回环，非回环也不证明远端可达。核对手机当前 IP、端口、热点隔离和防火墙；不要把 `0.0.0.0` 或另一台设备自己的回环填成目标。
- **面板打不开：** `[4/10]` 核验回环监听和能否交给浏览器，只检查密码文件是否存在，不读取或发送密码，也不打开浏览器。优先用 `panel-url`；无法确认监听属于 Magpie（例如受 SELinux 限制）时，不要在那个页面登录。
- **有 HTTP 响应却不能对话：** 401 核对网关 key 是否启用且完整；404 看实际请求路径；模型错误核对目录 ID 和 key 的权限。有目录却无回复，再查供应商登录、额度、模型能力和本体的请求日志。
- **原生通道报 `[::1]:53` 连接被拒：** 先看 `[8/10]` 从实际 `/etc/resolv.conf` 读出的名字服务器；若不符合预期，再手动与持久目录中的 `run/resolv.conf` 对照。模块用 `system/etc/resolv.conf` 提供 DNS，不启动本地 53 端口服务。首装或覆盖文件变化后要重启手机重新挂载；之后修改 DNS，重启服务仍见旧值时再重启手机。
- **HTTPS 证书出错：** `[6/10]` 看 `data/certs/ca-bundle.crt`。服务启动或调用 CLI 时会检查 Android 系统及 Conscrypt APEX 证书目录的指纹，缺包或指纹改变就重建。重建失败会保留旧包；检查系统证书、设备时间和日志，不要关闭 TLS 校验。

模块目录里的 `webroot/status.json` 是不含凭据的状态快照，`webroot/lastlog.txt` 是尽力脱敏的日志尾，两者权限均为 `0600`。快照 `running` 为 `true`（运行）、`false`（停止）或 `null`（无法核验）；WebUI 仍兼容旧布尔快照，遇到未知会清空旧 PID 和地址，doctor 也会报状态未知，不把读取失败当成已停止。默认约每 2.5 分钟生成新快照；超过 5 分钟、时间未知或读取失败都不能当成实时状态。调长巡检间隔也可能让快照过期，并不代表服务已停。反馈前再检查并遮盖密钥、面板密码、带 `?k=` 的链接及私有地址。
