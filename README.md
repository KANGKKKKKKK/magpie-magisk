<p align="center"><img src="docs/readme/flight-mark.png" width="276" alt="多条路由在 Magpie 喜鹊标志处交汇"></p>
<h1 align="center">Magpie 网关 · Android</h1>
<p align="center">聊天应用只填手机上的一个地址，AI 供应商交给 Magpie 连接。</p>
<p align="center"><strong><a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest">下载模块 ZIP</a></strong> · <a href="#从刷入模块到收到回复">快速上手</a> · <a href="#认识-magpie-面板">面板导览</a> · <a href="docs/operations.md">运维手册</a> · <a href="README_EN.md">English</a></p>

[Magpie](https://github.com/yetone/magpie) 把模型请求转发给你配置的供应商。这个 **Android Root 模块**负责让网关在手机上常驻：开机自动启动，意外退出后重新拉起，手动停止则在本次开机期间保持停止。客户端连接本机 API；供应商账号和模型在 Magpie 管理面板里配置。

<p align="center"><a href="docs/readme/screens/privacy-light.jpg"><img src="docs/readme/views/privacy-flow.webp" width="720" alt="Magpie 脱敏概览：从左侧 Eta 客户端，经过手机上的 Magpie，连到右侧的多个供应商"></a><br><em>脱敏面板里的请求流向：左边是客户端，右边是供应商。本文所有界面截图均可点开看全图。</em></p>

## 从刷入模块到收到回复

### 安装前确认

需要一台**已 Root 的 arm64 Android 手机**、能安装模块的 Root 管理器、可用的 `flock`（系统或 BusyBox 提供），以及一个能调用聊天模型的供应商。刷入前先备份，并确认知道如何禁用模块。**ZIP 里是 Android 服务脚本、状态页和可选磁贴，不含网关本体、模型、账号或 API 额度。**

<details>
<summary>真机检查环境：Android 14 / HyperOS 2.0、arm64、Magisk 31.1</summary>

KernelSU 和 APatch 有适配路径，但没有完整的真机流程验证。Android 10 真机尚未验证；v1.4.0 也未完整验证刷入、重启、升级和卸载全过程。[Android 10 的最低要求](tile-app/AndroidManifest.xml)只针对可选的控制中心磁贴 APK，不是网关的实测范围。

</details>

### 首次安装

1. **刷入模块，重启手机。** 从[发行页 → Assets](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest) 下载带版本号的 ZIP（如 `magpie-v1.4.0.zip`），不要选 *Source code (zip)*。[校验模块包](docs/operations.md#校验模块-zip)后，在管理器的「模块 → 从本地安装」里直接选 ZIP，不用解压。重启让模块和 DNS 文件覆盖生效。
2. **安装网关本体。** 刷入和开机都不会下载本体。在模块页点「执行」，核对版本、来源和大小；同意后在 **10 分钟内**再点一次。安装器会校验大小、SHA-256 和可执行文件实际报告的版本。已有可用本体就跳过这一步。
3. **启动网关，打开面板。** 再开一次「执行」菜单，**音量下换项，音量上执行**。若服务已停止，先选 **5 · 启动**；运行后选 **6 · 打开面板**。核验过的面板若要求密码，请在手机上用可信的 Root 文件查看器私下读取 `/data/adb/magpie/data/web.key`。
4. **添加供应商。** 在管理面板的[「供应商」](#该打开哪个面板)里配置要使用的服务，按需登录或填写供应商凭据，再启用一个聊天模型。

<details>
<summary>没有「执行」按钮，或读不到音量键？改用手机终端</summary>

Magisk 从 [v28.0 起支持模块「执行」按钮](https://github.com/topjohnwu/Magisk/releases/tag/v28.0)。本体就绪但读不到音量键时，「执行」会退回**一键启停**，不要靠反复点按来查状态。重启后，在手机终端输入 `su` 进入 root shell：

```sh
module=/data/adb/modules/magpie
cd "$module" || exit 1
sh scripts/install.sh status
```

`state=ready` 就不用下载。若是 `missing` 或 `broken`，先用 `sh scripts/install.sh plan` 只看方案。同意后再运行 `sh scripts/install.sh install --yes`；它按当前清单安装，也允许替换可用本体。不带 `--yes` 的 `install` 也不是只读预览：它和按钮共用确认窗口。

留在**同一个 root shell**，依次启动、查看状态、打开面板。状态应为 `running (PID …)`：

```sh
ctl=scripts/magpie.service
sh "$ctl" start
sh "$ctl" status
sh action.sh panel
```

</details>

### 接入客户端

在**同一台手机**的聊天应用里，添加一个**兼容 OpenAI** 的供应商。客户端不需要 root，也不用开启局域网模式。

- **接口地址（Base URL）：** 默认填 `http://127.0.0.1:3425/v1`。客户端会自动补 `/v1` 就不要再手填。
- **API Key：** 可填 `magpie-myapp` 作为本机客户端标识。回环访问不靠这个标识鉴权；这里不要填供应商密钥或面板密码。
- **模型：** 刷新模型列表，从 `GET /v1/models` 的结果里选实际的 `id`。使用路由组时，选列表返回的组名。

发一句 `hi`。**收到模型回复才算接通。** 进程在跑、面板能打开，甚至能列出模型，都不能证明供应商凭据和额度可用。接入 Anthropic、Gemini 或终端客户端，见[协议端点与请求示例](docs/operations.md#验证本机或局域网客户端)。

<details>
<summary>可选：让局域网里的平板或电脑接入</summary>

1. 先在 Magpie 面板创建并启用一把**网关密钥**，也可在手机上运行 `su -c 'magpie gateway-key add tablet'`。名称自定，创建时私下保存完整值。
2. 两台设备连同一可信 Wi-Fi 或手机热点。在手机的「执行」菜单选 **1** 切换到局域网，再选 **2** 查看实际监听。从默认配置切换时，**API** 监听 `0.0.0.0`（所有 IPv4 接口，不限于 Wi-Fi），**管理面板仍只监听本机回环**。
3. 在另一台设备的客户端里，把 `127.0.0.1` 换成**网关手机的局域网 IP**，填入完整网关密钥，再发消息。HTTP 不加密，请勿将任一端口转发到公网。用完切回「仅本机」，确认**两个监听**都已收回到回环地址。设置已保存，不等于监听已生效。

</details>

## 认识 Magpie 面板

### 该打开哪个面板？

**本体管理面板（P1）：配供应商、模型和网关密钥。** 在「执行」菜单选 **6**，浏览器会打开核验过的地址，默认是 `http://127.0.0.1:3430/`，不是 3425 端口上的客户端 API。也可在终端[只查面板地址](docs/operations.md#用终端或-tasker-控制服务)；没有返回地址就先[自检](#自检与排障)，不要猜地址登录。**面板密码（`web.key`）不是客户端的 API Key。**

<p><a href="docs/readme/screens/general.png"><picture><source media="(max-width: 540px)" srcset="docs/readme/views/general-nav.webp"><img src="docs/readme/screens/general.png" width="680" alt="管理面板常规设置的侧栏列有供应商、路由、路由组和网关"></picture></a><br><em>「设置 → 常规」：供应商和路由从侧栏进入。这里的「网关模式」调整面板显示哪些页面，不是局域网开关。</em></p>

**查 Android 服务状态，用模块状态页（P2）。** 通过 KernelSU WebUI 或 WebUI-X 等模块 WebUI 宿主打开。这里显示状态快照、监听信息和最近几行日志，不用来配供应商，也不提供密钥。支持 `ksu.exec` 的宿主核验监听后可能直接进入 P1；用 `#status` 可留在 P2。快照超过五分钟只表示信息已过期，不代表网关停了。

### 看哪些内容被脱敏

开启[本地脱敏](https://usemagpie.ai/docs/zh/masking)后，命中规则且设为「脱敏」的文本会在请求离开手机前被替换。回复中若有对应占位符，网关可以在本机换回原值。未命中的正文、图片和文件数据仍会发给供应商，截图里的文字不会被遮盖。

<p><a href="docs/readme/screens/privacy-dark.jpg"><img src="docs/readme/views/privacy-requests.webp" width="442" alt="深色脱敏视图：分类筛选下方逐条列出 Eta 请求和命中情况"></a><br><em>开头的流向图看整体；这里按请求查看，能看到具体是哪几次调用命中了规则。</em></p>

### 把 MCP 工具共享给其他应用

在「资源库 → MCP 服务器」启用 [MCP 路由](https://usemagpie.ai/docs/zh/mcp-router)。给同一台手机上的其他应用用时，把路由地址填进客户端的 **Streamable HTTP 类型 MCP 服务器设置**，不是模型的 Base URL。跨设备则要换成手机的局域网 IP，并给网关密钥设置适当限制：不受限的密钥还可能调用在手机上以程序形式运行的工具。不用 MCP 也能正常聊天。

<p><a href="docs/readme/screens/mcp-light.jpg"><img src="docs/readme/views/mcp-address.webp" width="350" align="top" alt="浅色 MCP 路由：服务器数、工具数和本机的路由地址"></a> <a href="docs/readme/screens/mcp-dark.jpg"><img src="docs/readme/views/mcp-servers.webp" width="350" align="top" alt="深色 MCP 资源库：一个服务器无法连接，另一个报告了可用工具"></a></p>

*浅色图看客户端该连哪个地址；深色图看这个地址背后有哪些服务器可用。这里的服务器和数量来自截图中的配置，并非模块自带。*

## 日常操作与配置

**先分清要更新哪一层。** Magpie「设置 → 关于」显示正在运行的网关本体版本和更新渠道。在 root 终端里，`magpie update check` 检查本体更新，`magpie update` 执行更新。**Android 模块**另由 Root 管理器通过[模块更新通道](update.json)更新。

<p><a href="docs/readme/screens/about-dark.jpg"><img src="docs/readme/views/update-channel.webp" width="620" alt="Magpie 关于页的更新渠道选项，截图中选中了每日版"></a><br><em>这里选择的是网关本体的更新渠道，不是模块 ZIP 的版本。</em></p>

- **启停服务：**「执行」菜单里的 **3 / 4 / 5** 分别是重启、停止、启动。要用[控制中心磁贴](tile-app/README.md)，刷入时按音量上选装；装好后先开磁贴 App 授予 root，再到控制中心编辑页添加 **Magpie**。长按磁贴可回到设置。
- **改监听或 DNS：** 模块提供 DNS 配置，并用 Android 现有系统证书生成 CA 证书包；不启动 DNS 服务器，也不安装根证书。改[持久配置](docs/operations.md#修改监听地址与运行参数)，不要改[模块内的模板](scripts/magpie.config)。
- **更新、回退与迁移：** 正常卸载会保留 `/data/adb/magpie`。旧版若把数据放在 `/data/adb/modules/magpie` 里，要在更新或卸载**之前**[备份并迁移](docs/operations.md#在更新或移除模块前保留数据)。[回退网关本体](docs/operations.md#安装或回退网关本体)只恢复二进制文件，不等于恢复用户数据。

## 自检与排障

在手机上运行十项只读自检：

```sh
su -c 'cd /data/adb/modules &&
  sh magpie/scripts/doctor.sh'
```

| 现象 | 先检查这里 |
| --- | --- |
| 模块装好了，网关没运行 | 用 `install.sh status` 查本体；刚刷入时没有本体是正常的。若已就绪，选「执行」→ 5。 |
| 手机能用，平板连不上 | 看 `[7/10]` 的实际 API 监听和手机的局域网 IP。遇到 401，核对网关密钥是否完整且已启用。 |
| 能列模型，聊天没回复 | 核对模型 ID、供应商登录状态和额度。遇到 404，检查协议和重复的 `/v1`。 |
| DNS 报错或状态显示滞后 | `[8/10]` 查 DNS。快照过期就直接查服务状态；`[9/10]` 可检查磁贴。 |

[诊断与日志位置](docs/operations.md#用自检和日志定位故障) · [提交模块问题](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose) · [供应商、模型或账号问题 → Magpie 上游](https://github.com/yetone/magpie/issues)。反馈时请附模块版本、设备、Android 版本、Root 管理器及其版本，以及脱敏后的自检输出。**请从日志和截图里移除密钥、面板密码及带 `?k=` 的链接。**

## 开发与贡献

[运维手册](docs/operations.md) · [历史发行版](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [变更记录](CHANGELOG.md) · [模块 Issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues) · [![main 分支 CI 状态](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml)

<details>
<summary>源码入口、主机测试与本地构建</summary>

从[开机看门狗](service.sh)、[服务控制器](scripts/magpie.service)和[本体安装器](scripts/install.sh)入手。[状态页](webroot/index.html)和[磁贴](tile-app/)是两个独立入口。修复问题请附回归用例，改文档请同步中英文。

在 Linux 上运行 `sh tests/run-all.sh`。Shell 部分共 **801 条断言**，另有 **453 条 JVM 用例**、155 个 Python 用例及 13 个 WebUI 用例。它们是主机检查，不是真机兼容性结论。依赖和夹具见[测试说明](tests/README.md)。

运行 `sh build.sh dist` 构建时，需要自己的测试签名密钥或签名匹配的预签名磁贴 APK；全新克隆都没有。见[磁贴构建说明](tile-app/README.md#构建)和[发布验真策略](docs/release-policy.md)。不要提交凭据，也不要把测试签名包当作正式版分发。

</details>

Android 模块使用 [MIT 许可证](LICENSE)。独立分发的 [Magpie 网关](https://usemagpie.ai)归上游作者所有。早期脚本整理和文档撰写得到了 [DeepSeek](https://github.com/deepseek-ai) 的辅助。
