# <img src="tile-app/res/mipmap-xxxhdpi/ic_launcher.png" width="40" height="40" alt="Magpie 磁贴图标"> Magpie 网关 · Android

**简体中文** · [English](README_EN.md) · [![main 分支 CI 状态](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml)

[Magpie](https://github.com/yetone/magpie) 把你使用的 AI 供应商接到同一个地址。这个 Root 模块让网关在 Android 手机上常驻：在 Magpie 里配好供应商，手机上的聊天客户端就能使用；需要时，也可以分享给平板或电脑。

**[下载模块](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest)** · [首次安装](#首次安装) · [接入客户端](#接入客户端) · [自检与排障](#自检与排障) · [进阶手册](docs/operations.md)

- **不用一直开着终端。** 开机自动启动，进程意外退出时由看门狗重新拉起；如果是你主动停止，本次开机就不会再自动启动。
- **默认只在手机上使用。** API 和管理面板都监听本机回环地址。用菜单切到局域网时，只开放 API，管理面板仍留在手机上。
- **补齐 Android 上的网络环境。** 模块为网关的 Go 网络请求提供 DNS 配置，并用设备已有的系统根证书生成 CA 证书包；不安装新的根证书，也不启动 DNS 服务器。

## 安装前确认

需要一台已 Root 的 **arm64 Android 手机**，以及能安装模块的 Root 管理器。刷入前请先备份，并确认知道手机无法正常启动时如何禁用模块。ZIP 里有服务脚本、模块状态页和可选的控制中心磁贴，**不含 Magpie 网关本体，也不附带模型、账号或额度**。

| 项目 | 要求与验证范围 |
| --- | --- |
| 手机与管理器 | 项目记录的真机检查环境是 **Android 14 / HyperOS 2.0、arm64、Magisk 31.1**。脚本有 KernelSU 和 APatch 适配路径，但未验证这两种环境的完整真机流程。安装器不提供 arm32 或 x86 构建。 |
| 管理器操作 | Magisk 从 [v28.0 起支持模块的 `action.sh`](https://github.com/topjohnwu/Magisk/releases/tag/v28.0)，也就是模块页的「执行」按钮。没有按钮可用下文的终端命令。安装本体和启停服务需要可用的 `flock`，可来自系统或 Root 管理器自带的 BusyBox。 |
| 可选磁贴 | [磁贴 APK](tile-app/AndroidManifest.xml) 要求 Android 10（API 29）及以上。这是 **APK 的安装下限**，不是网关的实测系统范围。不装磁贴也能使用网关。 |

Android 10 真机尚未验证；v1.4.0 也未做完整的真机刷入、重启、升级和卸载验证。主机测试或一次状态检查不等于这些流程已测通。

## 首次安装

1. **刷入模块，先重启手机。** 到[正式发行页 → Assets](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest) 下载带版本号的模块包（v1.4.0 对应 `magpie-v1.4.0.zip`），**不要选** GitHub 自动生成的 `Source code (zip)`。打开管理器 → 模块 → 从本地安装，直接选 ZIP，不用解压。刷入时不会下载网关本体；重启后模块和 DNS 文件覆盖才会生效。[如何校验模块包](docs/operations.md#安装或回退网关本体)。
2. **安装网关本体。** 回到模块页点「执行」。全新安装会先列出版本、来源和下载大小；确认后，在 **10 分钟**内再点一次才开始下载。已有可用本体则跳过下载。安装器会核对大小、SHA-256，并实际运行候选文件检查版本，才会替换现有文件。
3. **启动服务，打开 Magpie。** 在「执行」菜单里，**音量下换项，音量上执行**。若显示已停止，选 **5 · 启动**；再选 **6 · 打开面板**（读不到音量键时请用下面的终端命令）。看到“本体已安装”只代表文件就位，不代表服务已经运行。
4. **添加自己的供应商。** 在刚打开的 Magpie 本体面板里登录供应商或填入其 API 凭据，再启用一个聊天模型。已有配置可以直接[接入客户端](#接入客户端)。

<details>
<summary>没有「执行」按钮，或读不到音量键？在手机终端操作</summary>

先检查本体：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
```

`state=ready` 表示可以跳到启动服务。如果是 `missing` 或 `broken`，用下面的命令**只看方案，不安装**：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

同意下载后，再执行 `su -c 'sh /data/adb/modules/magpie/scripts/install.sh install --yes'`。这会按当前清单安装，也允许覆盖可用本体。不带 `--yes` 的 `install` **也不是只读预览**：终端和管理器「执行」共用同一个确认窗口。

本体就位后：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/action.sh panel'
```

状态应为 `running (PID …)`。最后一条命令用浏览器打开已核验的本机面板地址，不把密码传给浏览器。读不到音量键且已有可用本体时，点「执行」会退回**一键启停**；只想查看状态时请用明确的子命令。

</details>

## 接入客户端

**同一台手机**上，在聊天客户端里新建一个兼容 OpenAI 的供应商。使用模块默认端口时，填写：

| 客户端字段 | 填写内容 |
| --- | --- |
| 接口地址（Base URL） | `http://127.0.0.1:3425/v1`。如果客户端会自动补 `/v1`，就不再手填这段。 |
| API Key | 可填 `magpie-myapp` 作为本机客户端标识；回环访问不靠这个标识鉴权。 |
| 模型 | 刷新模型列表，从 `GET /v1/models` 返回的结果里选实际的 `id`。路由组直接用返回的组名。 |

发一句 `hi`，**收到模型回复**才算接通。进程在跑、面板能打开，甚至能列出模型，都还没验证供应商账号和额度。需要 Anthropic、Gemini 或终端接入时，见[协议端点和请求示例](docs/operations.md#验证本机或局域网客户端)。

**平板或电脑**接入时，先在 Magpie 创建并启用一把**网关密钥**，也可在手机上用 `su -c 'magpie gateway-key add tablet'` 创建，私下保存完整值。两台设备连同一可信 Wi-Fi 或手机热点。在「执行」菜单选 **1 · 切换网关** 到局域网，再选 **2 · 查看接入信息**，核对实际监听。客户端地址中的 `127.0.0.1` 要换成**手机的局域网 IP**，密钥要用刚才创建的完整网关密钥，名称不必叫 `Magpie`。

> [!WARNING]
> 从默认配置切到局域网时，API 会监听 `0.0.0.0`（所有 IPv4 接口），不限于当前 Wi-Fi。传输仍是 HTTP，不要把这两个端口转发到公网。用完切回「仅本机」，确认 **API 和管理面板**都已收回到回环地址。配置已保存，不等于监听已生效。

## 该打开哪个面板？

**Magpie 本体面板（P1）**用来配供应商、模型和网关密钥。「执行」→ **6** 会用外部浏览器打开它。只想查地址，可运行 `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'`；默认通常是 `http://127.0.0.1:3430/`。命令没有返回地址时先自检，不要在猜测的页面上登录。已核验的面板若要求登录，请在自己的手机上用可信的 Root 文件查看器读取 `/data/adb/magpie/data/web.key`（默认路径）。这是面板密码，**不是填给客户端的 API Key**。

**模块状态页（P2）**用来看服务状态、监听信息和日志尾，不用来配供应商或取密钥。它需要 KernelSU WebUI 或 WebUI-X 等宿主；有 `ksu.exec` 的宿主可在核验监听后直接进入 P1，地址带 `#status` 则留在 P2。超过五分钟的状态快照会标为过期，不代表网关已经停止。

<p><a href="docs/panel-magpie.jpg"><img src="docs/previews/management.png" width="268" alt="本体面板（P1）：Magpie 关于页和版本信息"></a> <a href="docs/panel.png"><img src="docs/previews/status.png" width="268" alt="模块状态页（P2）：运行状态和 API 接入信息"></a></p>

*历史截图局部，依次为本体面板和模块状态页。点图可看旧版全图；请勿按旧截图找密钥，当前状态页不提供密钥。*

## 日常操作与配置

- **控制服务：**「执行」菜单 **3** 重启、**4** 停止、**5** 启动、**7** 退出。终端或 Tasker 自动化请用[带参数的命令](docs/operations.md#用终端或-tasker-控制服务)。
- **控制中心磁贴：** 刷入时音量上选装，音量下跳过并撤销之前的补装请求；15 秒不按不会新增请求。选装后先打开磁贴 App 授予 root，再到控制中心的编辑页添加 **Magpie**。长按磁贴可回到设置页，隐藏了桌面图标也不例外。[磁贴说明](tile-app/README.md)。
- **监听地址与 DNS：** 改持久配置 `/data/adb/magpie/scripts/magpie.config`，不要改模块里的[默认模板](scripts/magpie.config)。`MAGPIE_ADDR` 管 API、`MAGPIE_WEB_ADDR` 管面板、`MAGPIE_DNS` 管网关 DNS。共享 API 时请明确把面板留在回环地址。配置由 **root Shell 加载**，只用可信内容，保留 `0600` 权限。修改监听或 DNS 后重启服务。[完整配置和生效时机](docs/operations.md#修改监听地址与运行参数)。
- **更新与移除：** **模块**走管理器的[更新通道](update.json)；**网关本体**用 `su -c 'magpie update check'` 检查、`su -c 'magpie update'` 更新。在管理器里移除模块，默认保留 `/data/adb/magpie` 中的供应商、密钥和其他数据。旧版若把数据放在 `/data/adb/modules/magpie` 下，务必[先备份并迁移，再更新或移除](docs/operations.md#在更新或移除模块前保留数据)。

## 自检与排障

先跑十项只读自检，分清配置写的是什么、进程实际监听在哪里：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
```

| 现象 | 先检查这里 |
| --- | --- |
| 模块装好了，但网关没运行 | 用 `install.sh status` 查本体。刚刷入时本体缺失是正常的；若已就绪，选「执行」→ **5**，再看 `/data/adb/magpie/run/magpie.log`。 |
| 手机可用，平板超时或报 401 | 用 `[7/10]` 核对 API 的**实际监听**，客户端填手机的局域网 IP。401 要检查是否用了已启用的完整**网关密钥**，而不是 `web.key` 或掩码。 |
| 能列模型，聊天却失败 | 检查供应商登录、可用额度和实际模型 ID。遇到 404，确认没有重复 `/v1` 或选错协议。 |
| DNS 报 `[::1]:53` 连接被拒绝 | 看 `[8/10]` 从实际 `/etc/resolv.conf` 读出了哪些 DNS 服务器。刷模块后需要重启；模块不会在 53 端口启动 DNS 服务。 |
| 状态页或磁贴还显示旧状态 | P2 读的是快照，可直接查服务状态。磁贴先展开控制中心刷新，再看 `[9/10]` 的 root 授权与冻结检查。 |

[更多症状和日志位置](docs/operations.md#用自检和日志定位故障)。模块本身的问题请[提交 Issue](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose)，附模块版本、设备、Android 版本、Root 管理器及其版本，以及脱敏后的自检输出。**请从日志和截图中删去 API Key、面板密码及带 `?k=` 的链接。** 供应商、模型或账号问题请到 [Magpie 上游](https://github.com/yetone/magpie/issues) 反馈。

## 开发与贡献

服务主线是[开机看门狗](service.sh) → [启停控制器](scripts/magpie.service)。首次下载由[本体安装器](scripts/install.sh)负责，[模块状态页](webroot/index.html)和[磁贴](tile-app/)是使用这套服务的两个入口。

在 Linux 上准备 Python 3、JDK（含 `keytool`）、ShellCheck、Node.js 18+、curl 和 OpenSSL，再运行 `sh tests/run-all.sh`。主机套件中，Shell 部分有 **801 条断言**，另有 **453 条 JVM 用例**、155 个 Python 用例、13 个 WebUI 用例。这些数字不是设备兼容性结论。依赖、夹具和覆盖范围见[测试说明](tests/README.md)。

本地构建模块 ZIP：为**自己的测试密钥**设置 `MAGPIE_KEYSTORE` 和 `MAGPIE_KS_PASS` 后运行 `sh build.sh dist`；也可在仓库根目录提供版本与签名匹配的 `magpie-tile.apk`。全新克隆不含这两样。详见[磁贴构建说明](tile-app/README.md#构建)和[发布验真策略](docs/release-policy.md)。不要提交凭据，也不要把测试签名包当正式版分发。

修复问题时请附复现步骤和回归用例；改文档请同步中英文。[历史发行版](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [变更记录](CHANGELOG.md) · [模块 Issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues)。

本模块使用 [MIT 许可证](LICENSE)。独立分发的 [Magpie 网关](https://usemagpie.ai) 归上游作者所有。早期脚本整理和文档撰写得到了 [DeepSeek](https://github.com/deepseek-ai) 的辅助。
