<p align="center">
  <img src="tile-app/res/mipmap-xxxhdpi/ic_launcher.png" width="144" height="144" alt="Magpie 磁贴图标">
</p>

<h1 align="center">Magpie 网关 · Android</h1>

<p align="center"><strong>简体中文</strong> · <a href="README_EN.md">English</a></p>

<p align="center">
  <strong>把 Android 手机变成随身 AI 网关。</strong><br>
  连接多家 AI 供应商，供本机与局域网设备统一接入。
</p>

<p align="center">开机自启 · 崩溃恢复 · 控制中心磁贴 · Web 管理面板</p>

<p align="center">
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest"><img src="https://img.shields.io/github/v/release/KANGKKKKKKK/magpie-magisk?style=for-the-badge&amp;label=Release&amp;color=F97316" alt="最新模块版本"></a>
  <a href="docs/operations.md"><img src="https://img.shields.io/badge/%E6%96%87%E6%A1%A3-%E4%BD%BF%E7%94%A8%E6%8C%87%E5%8D%97-0284C7?style=for-the-badge" alt="文档：使用指南"></a>
</p>

<p align="center">
  <a href="#安装前确认"><img src="https://img.shields.io/badge/Root-Magisk%20%7C%20KernelSU%20%7C%20APatch-E05D44?style=for-the-badge" alt="Root 管理器：Magisk、KernelSU、APatch；验证范围见安装前确认"></a>
</p>

<p align="center">
  <a href="#安装前确认"><img src="https://img.shields.io/badge/Android-arm64-3DDC84?style=for-the-badge&amp;logo=android&amp;logoColor=white" alt="运行平台：Android arm64，需要 Root"></a>
  <a href="https://github.com/yetone/magpie"><img src="https://img.shields.io/badge/Powered_by-Magpie-8B5CF6?style=for-the-badge" alt="基于 Magpie 网关"></a>
</p>

<p align="center">
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/KANGKKKKKKK/magpie-magisk/ci.yml?branch=main&amp;style=for-the-badge&amp;label=CI" alt="主分支 CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/KANGKKKKKKK/magpie-magisk?style=for-the-badge" alt="模块许可证"></a>
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/stargazers"><img src="https://img.shields.io/github/stars/KANGKKKKKKK/magpie-magisk?style=for-the-badge&amp;label=Stars&amp;color=EAB308" alt="GitHub Star 数"></a>
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases"><img src="https://img.shields.io/github/downloads/KANGKKKKKKK/magpie-magisk/total?style=for-the-badge&amp;label=Downloads&amp;color=2563EB" alt="发行附件累计下载次数，非用户数"></a>
</p>

<p align="center">
  <a href="https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest"><strong>下载模块</strong></a> ·
  <a href="#magpie-界面展示">界面展示</a> ·
  <a href="#首次安装">首次安装</a> ·
  <a href="#接入客户端">接入客户端</a> ·
  <a href="#自检与排障">自检与排障</a> ·
  <a href="docs/operations.md">进阶手册</a> ·
  <a href="CHANGELOG.md">更新记录</a>
</p>

---

## 项目简介

[Magpie](https://github.com/yetone/magpie) 让聊天客户端用同一个 API 访问不同的 AI 供应商。这个 root 模块让网关常驻 Android 手机。配好供应商后，可以从本机接入，也可以把 API 共享给局域网内的平板或电脑。

- **不用一直开着终端。** 网关随手机启动，意外退出时由模块重启。通过模块手动停止后，本次开机期间不会再自动启动。
- **默认仅限本机。** API 和管理面板都只监听本机回环地址。切到局域网模式后，其他设备可以接入 API，管理面板仍只在手机上开放。
- **DNS 与证书。** 模块为网关的 Go 网络请求提供 DNS 配置，并用 Android 已有的系统根证书生成 CA 证书包。它不会安装新的根证书，也不运行 DNS 服务器。

## 安装前确认

需要一台已取得 root 权限的 **arm64 Android 手机**和支持模块的 root 管理器。刷入前先备份，并了解手机无法启动时如何禁用模块。ZIP 内含服务脚本、状态页和可选的控制中心磁贴，**不含网关本体、模型、账号或 API 额度**。

| 项目 | 要求与验证范围 |
| --- | --- |
| 手机与管理器 | 真机检查环境为 **Android 14 / HyperOS 2.0、arm64、Magisk 31.1**。脚本也适配 KernelSU 和 APatch，但这两种环境均未做完整的真机验证。安装器不提供 arm32 或 x86 版本。 |
| 管理器操作 | Magisk 从 [v28.0](https://github.com/topjohnwu/Magisk/releases/tag/v28.0) 起支持模块的 `action.sh`，对应模块页的「执行」按钮。没有按钮时，可用下文的终端命令。安装本体和启停服务都需要 `flock`，可由系统或管理器自带的 BusyBox 提供。 |
| 可选磁贴 | [磁贴 APK](tile-app/AndroidManifest.xml) 要求 Android 10（API 29）及以上。**这个下限只针对磁贴**，不能据此判断网关支持哪些系统。不装磁贴也能使用网关。 |

已在上述真机环境用 v1.4.1 的配套测试包验证从 v1.4.0 升级、重启激活，以及解锁状态下通过磁贴停止、启动并恢复本机 API。

另有局部磁贴验收：ColorOS 17 / KernelSU 已验证隐藏桌面图标、隐藏后长按磁贴进入设置，以及运行状态与磁贴显示一致；Redmi K50（Android 14 / HyperOS 2 / Magisk）已验证 v1.4.3 的原签名磁贴 App 覆盖更新、保留磁贴顺序和图标隐藏设置，并确认控制中心显示效果，未刷入模块或重启网关。局部验收不等于全流程验证；KernelSU / APatch 仍未做完整真机验证，Android 10、锁屏启停和卸载也尚未覆盖。

## 首次安装

1. **刷入模块并重启。** 在[发行页 → Assets](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest) 下载带版本号的 `magpie-v*.zip`，**不要选** `Source code (zip)`。[校验模块包](docs/operations.md#安装或回退网关本体)后，到管理器的「模块 → 从本地安装」直接选 ZIP，不用解压。如需磁贴，在刷入提示出现时按音量上。重启后模块和 DNS 配置才会生效；刷入时不会下载网关本体。
2. **安装网关本体。** 已有可用本体可跳过。否则，点「执行」查看版本、来源和下载大小，在 **10 分钟**内再点一次确认。安装器会重新读取清单，核对文件大小和 SHA-256，再运行新文件检查版本，通过后才安装。
3. **启动服务，打开面板。** 本体就绪后再点「执行」进入菜单。按**音量下**切换到下一项，按**音量上**执行。若服务已停止，先选 **5 · 启动**；服务运行后再选 **6 · 打开面板**。菜单读不到音量键时，请用下文的终端命令。
4. **添加供应商。** 在 Magpie 管理面板中登录供应商账号或填写其 API 凭据，再启用一个聊天模型。已经配好就可以[接入客户端](#接入客户端)。

<details>
<summary>没有「执行」按钮或菜单读不到音量键时，改用手机终端</summary>

先检查网关本体是否可用：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
```

显示 `state=ready` 就可以直接启动服务。若为 `missing` 或 `broken`，用下面的命令**只看下载方案，不安装**：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

确认安装后，运行 `su -c 'sh /data/adb/modules/magpie/scripts/install.sh install --yes'`。这会按当前清单安装，可能覆盖可用本体。**只想预览请用上面的命令**：不带 `--yes` 的 `install` 与「执行」共用确认窗口，可能直接开始下载。

本体就绪后，依次启动服务、查看状态、打开面板：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/action.sh panel'
```

状态应显示 `running (PID …)`。最后一条命令会在浏览器中打开已核验的本机地址，不会传递面板密码。本体可用但菜单读不到音量键时，点「执行」会**启动或停止服务**。只查状态请用上面的状态命令。

</details>

## 接入客户端

**在网关所在的手机上**，给聊天客户端添加一个兼容 OpenAI 的供应商。使用默认端口时，填写：

| 客户端字段 | 填写内容 |
| --- | --- |
| 接口地址（Base URL） | `http://127.0.0.1:3425/v1`。如果客户端会自动补 `/v1`，就省略这段。 |
| API 密钥 | 可填 `magpie-myapp`。通过本机回环地址访问时，它只标识客户端，不用于身份验证。 |
| 模型 | 刷新模型列表，从 `GET /v1/models` 返回的结果中选一个 `id`。使用路由组时，填返回的组名。 |

发一句 `hi`，看能否**收到模型回复**。即使面板能打开、客户端能列出模型，供应商凭据仍可能无效，额度也可能已用完。使用 Anthropic、Gemini 或命令行客户端时，见[协议端点和请求示例](docs/operations.md#验证本机或局域网客户端)。

**用平板或电脑接入**：在 Magpie 面板创建并启用一把**网关密钥**，也可在手机上运行 `su -c 'magpie gateway-key add tablet'` 创建。妥善保存完整密钥。两台设备连同一可信 Wi-Fi，或让另一台设备连接手机热点。如果手机仍在「仅本机」模式，选「执行」菜单 **1** 切到局域网。用 **2 · 查看接入信息** 确认只有 API 对外监听。客户端里的 `127.0.0.1` 要换成**手机的局域网 IP**，密钥填完整值，名称不必是 `Magpie`。

> [!WARNING]
> 从默认配置切到局域网模式后，API 会监听 `0.0.0.0`（所有 IPv4 接口，不限于 Wi-Fi）。HTTP 不加密，请勿将任一端口转发到公网。用完切回「仅本机」，确认 **API 和管理面板**都只监听回环地址，不要只看已保存的配置。

## 管理面板与模块状态页

**Magpie 管理面板**用来配置供应商、模型和网关密钥。选「执行」→ **6** 可在浏览器中打开。只想查地址时，运行 `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'`（默认 `http://127.0.0.1:3430/`）。没有返回地址就先自检，不要猜地址登录。若面板要求密码，请在手机上用可信的 root 文件查看器读取 `/data/adb/magpie/data/web.key`（默认路径）。**它不是客户端的 API 密钥。**

**模块状态页**显示服务状态快照和最近的日志，不能配置供应商。API 地址来自配置；只有生成快照时核验过的面板地址才会显示。用 KernelSU WebUI、WebUI-X 等宿主打开模块状态页。支持 `ksu.exec` 的宿主核验监听后可能直接打开 Magpie 管理面板；在地址末尾加 `#status` 可留在模块状态页。快照超过五分钟只表示信息过期，不代表服务已停止。

<p><a href="docs/panel.png"><img src="docs/previews/status.png" width="268" alt="模块状态页：运行状态和 API 接入信息"></a></p>

*旧版模块状态页的局部截图，点图可看全图。当前的状态快照不含密钥，分享日志前仍需检查。*

## Magpie 界面展示

这六张图来自同一套 Magpie 配置。**点图可看原尺寸截图。** 图中的供应商、服务器数量和统计数据都是示例，版本也不一定是最新的。

### 常规设置

<p align="center"><a href="docs/screenshots/general.png"><img src="docs/screenshots/previews/general.webp" width="760" alt="Magpie 常规设置：侧栏包含供应商、路由、路由组和网关，右侧可设置主题、强调色与网关模式"></a></p>

*「网关模式」决定面板显示哪些页面，不控制局域网访问。*

### 本地脱敏 · 浅色与深色

<p align="center">
<a href="docs/screenshots/privacy-light.jpg"><img src="docs/screenshots/previews/privacy-light.webp" width="300" alt="浅色脱敏面板：客户端经过 Magpie 连接供应商的流向图，以及逐条请求的脱敏记录"></a>
<a href="docs/screenshots/privacy-dark.jpg"><img src="docs/screenshots/previews/privacy-dark.webp" width="300" alt="深色脱敏面板：脱敏统计、请求流向和分类筛选，展示与浅色模式相同的布局"></a>
</p>

*开启[本地脱敏](https://usemagpie.ai/docs/zh/masking)后，可查看请求去向和规则命中记录。未命中的正文、图片和文件数据仍会发给供应商。*

### MCP 路由与资源库 · 浅色与深色

<p align="center">
<a href="docs/screenshots/mcp-light.jpg"><img src="docs/screenshots/previews/mcp-light.webp" width="300" alt="浅色 MCP 资源库：MCP 路由地址、按需加载工具和代码模式，以及已配置的服务器列表"></a>
<a href="docs/screenshots/mcp-dark.jpg"><img src="docs/screenshots/previews/mcp-dark.webp" width="300" alt="深色 MCP 资源库：路由开关和各服务器的连接状态、可用工具数"></a>
</p>

*在「资源库 → MCP 服务器」配置 [MCP 路由](https://usemagpie.ai/docs/zh/mcp-router)，服务器需自行添加。将路由地址填入客户端的 MCP 服务器设置，类型选 Streamable HTTP；不要填到模型的 Base URL 栏。*

### 关于与更新

<p align="center"><a href="docs/screenshots/about-dark.jpg"><img src="docs/screenshots/previews/about-dark.webp" width="300" alt="Magpie 关于页：本体版本、自动更新、更新渠道、下载源与更新源设置"></a></p>

*这里的更新渠道只针对 Magpie 网关本体，Android 模块单独通过 root 管理器更新。*

## 日常操作与配置

- **启停服务**：「执行」菜单中，**3** 重启服务，**4** 停止，**5** 启动，**7** 退出菜单。终端或 Tasker 请用[服务控制命令](docs/operations.md#用终端或-tasker-控制服务)。
- **控制中心磁贴**：刷入时按音量上选装，按音量下跳过并取消之前的补装请求。15 秒内不按键，原有选择不变。装好后打开磁贴应用，授予 root 权限，再到控制中心添加 **Magpie**。即使隐藏了桌面图标，也能长按磁贴打开设置。[磁贴说明](tile-app/README.md)。
- **监听地址与 DNS**：修改 `/data/adb/magpie/scripts/magpie.config`，不要改[模块模板](scripts/magpie.config)。`MAGPIE_ADDR` 设置 API 地址，`MAGPIE_WEB_ADDR` 设置面板地址，`MAGPIE_DNS` 设置 DNS 服务器。共享 API 时，把面板明确设为回环地址。配置由 **root shell** 执行，只写入可信内容，权限保持为 `0600`。修改地址或 DNS 后请重启服务。[配置说明](docs/operations.md#修改监听地址与运行参数)。
- **更新与移除**：root 管理器通过[更新通道](update.json)更新**模块**。**网关本体**用 `su -c 'magpie update check'` 检查更新，用 `su -c 'magpie update'` 更新。移除模块通常会保留 `/data/adb/magpie` 中的配置、密钥等数据。旧版若把数据放在 `/data/adb/modules/magpie` 下，务必[先备份并迁移，再更新或移除模块](docs/operations.md#在更新或移除模块前保留数据)。

## 自检与排障

在手机上运行十项只读自检，可对照配置地址和实际监听地址：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
```

| 现象 | 检查方法 |
| --- | --- |
| 模块已安装，但网关没运行 | 用 `install.sh status` 查本体。刚刷入模块时没有本体是正常的；若本体已就绪，选「执行」→ **5** 启动，再看 `/data/adb/magpie/run/magpie.log`。 |
| 手机能用，平板超时或报 401 | 看 `[7/10]` 中 API 的**实际监听地址**，并核对客户端中的手机局域网 IP。遇到 401，确认使用的是完整且已启用的**网关密钥**，而不是 `web.key` 或打码后的密钥。 |
| 能列出模型，但聊天失败 | 检查供应商登录状态、剩余额度和模型 ID。遇到 404，检查协议是否选对、客户端是否重复添加了 `/v1`。 |
| DNS 报错：`[::1]:53` 拒绝连接 | 看 `[8/10]` 从 `/etc/resolv.conf` 读到了哪些 DNS 服务器。刷入后须重启手机，DNS 配置才会生效。模块不会在 53 端口运行 DNS 服务器。 |
| 状态页或磁贴显示旧状态 | 模块状态页显示的是快照，可用服务状态命令查当前状态。若是磁贴，先展开控制中心刷新，再用 `[9/10]` 检查 root 授权和应用冻结情况。 |

更多症状和日志位置见[排障指南](docs/operations.md#用自检和日志定位故障)。[反馈模块问题](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose)时，请附设备型号、Android 和模块版本、root 管理器名称及版本，以及脱敏后的自检输出。**分享日志和截图前，请删去 API 密钥、面板密码及含 `?k=` 的链接。** 供应商、模型或账号问题请向 [Magpie 上游项目](https://github.com/yetone/magpie/issues)反馈。

## 开发与贡献

[开机看门狗](service.sh)监控网关，[服务控制器](scripts/magpie.service)负责启停，[安装器](scripts/install.sh)下载网关本体。[状态页](webroot/index.html)显示服务快照；[控制中心磁贴](tile-app/)可启动或停止服务。

在 Linux 上运行 `sh tests/run-all.sh`，需要 Python 3、JDK（含 `keytool`）、ShellCheck、Node.js 18+、curl 和 OpenSSL。Shell 套件有 **904 条断言**，另有 **470 条 JVM 用例**、178 个 Python 用例和 13 个 WebUI 用例。这些主机测试不能代替 Android 真机验证。依赖、夹具和覆盖范围见[测试说明](tests/README.md)。

构建模块 ZIP 时，为**自己的测试签名密钥**设置 `MAGPIE_KEYSTORE` 和 `MAGPIE_KS_PASS`，或在仓库根目录放入版本和签名符合要求的 `magpie-tile.apk`，再运行 `sh build.sh dist`。全新克隆不含密钥或预签名 APK。见[磁贴构建说明](tile-app/README.md#构建)和[发布验真策略](docs/release-policy.md)。不要提交凭据，也不要把测试签名包当正式版分发。

修复问题时，请附上复现步骤和回归测试；修改文档时，请同步更新中英文。[历史发行版](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [变更记录](CHANGELOG.md) · [模块 Issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues)。

Android 模块采用 [MIT 许可证](LICENSE)。[Magpie 网关](https://usemagpie.ai)单独分发，版权归上游作者所有。[DeepSeek](https://github.com/deepseek-ai) 协助了早期的脚本整理和文档撰写。

## Star 历史

[![Star History Chart](https://api.star-history.com/svg?repos=KANGKKKKKKK/magpie-magisk&type=Date)](https://star-history.com/#KANGKKKKKKK/magpie-magisk&Date)
