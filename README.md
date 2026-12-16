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
  <a href="#首次安装"><img src="https://img.shields.io/badge/Root-Magisk%20%7C%20KernelSU%20%7C%20APatch-E05D44?style=for-the-badge" alt="Root 管理器：Magisk、KernelSU、APatch"></a>
</p>

<p align="center">
  <a href="#首次安装"><img src="https://img.shields.io/badge/Android-arm64-3DDC84?style=for-the-badge&amp;logo=android&amp;logoColor=white" alt="运行平台：Android arm64，需要 Root"></a>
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
  <a href="#首次安装">首次安装</a> ·
  <a href="#接入客户端">接入客户端</a> ·
  <a href="#magpie-界面展示">界面展示</a> ·
  <a href="#自检与排障">自检与排障</a> ·
  <a href="docs/operations.md">进阶手册</a> ·
  <a href="CHANGELOG.md">更新记录</a>
</p>

---

## 项目简介

在 [Magpie 网关](https://github.com/yetone/magpie)里配好 AI 供应商，各个聊天客户端就能通过同一套 API 调用模型。本模块负责在 Android 手机上安装和运行网关。

- **不用一直开着终端。** 网关随手机启动，意外退出时由模块重启。通过模块手动停止后，本次开机期间不会再自动启动。
- **默认仅限本机。** API 和管理面板都只监听本机回环地址。切到局域网模式后，其他设备可以接入 API，管理面板仍只在手机上开放。
- **DNS 与证书。** 模块为网关的 Go 网络请求提供 DNS 配置，并用 Android 已有的系统根证书生成 CA 证书包。它不会安装新的根证书，也不运行 DNS 服务器。

## 首次安装

需要一台已取得 root 权限的 arm64 Android 手机，使用 Magisk、KernelSU 或 APatch 作为管理器。模块 ZIP 不含网关本体，刷入和开机时都不会自动下载本体。

1. **刷入模块并重启。** 从[发布页](https://github.com/KANGKKKKKKK/magpie-magisk/releases/latest)下载带版本号的 `magpie-v*.zip`，**不要选** `Source code (zip)`。[校验模块包](docs/operations.md#校验模块-zip)后，在管理器的「模块 → 从本地安装」里直接选 ZIP，不用解压。想装控制中心磁贴，就在刷入提示出现时按音量上键。重启手机后，模块和 DNS 配置才会生效。
2. **安装网关本体。** 已有可用本体就跳到第 3 步。**只想看下载方案，用下方的 `install.sh plan`。** 首次安装且服务已停止时，点「执行」查看版本、来源和大小，默认 **10 分钟**内再点一次就开始下载。如果刚在终端用不带 `--yes` 的 `install` 看过方案，点按钮就可能直接确认下载。
3. **启动服务，打开面板。** 本体就绪后点「执行」打开菜单。按音量下键换项，音量上键确认。服务已停止就先选 **5 · 启动**，运行后选 **6 · 打开面板**。设备读不到音量键时请用下方终端命令，不要反复点「执行」。
4. **添加供应商。** 在面板登录供应商账号或填写供应商的 API 凭据，再启用一个聊天模型。已经配好的，直接[接入客户端](#接入客户端)。

<details>
<summary>手机终端命令（只想预览、没有「执行」按钮或读不到音量键时用）</summary>

先检查网关本体是否可用：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh status'
```

显示 `state=ready` 就可以直接启动服务。若为 `missing` 或 `broken`，用下面的命令**只看下载方案，不安装**：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/install.sh plan'
```

确定要安装或重装，再运行 `su -c 'sh /data/adb/modules/magpie/scripts/install.sh install --yes'`。安装器会重新读取清单，核对下载文件的大小和 SHA-256，再运行新本体检查版本，全部通过才安装。`--yes` 允许覆盖已有的可用本体；去掉它也不等于只预览。

本体就绪后，依次启动服务、查看状态、打开面板：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service start'
su -c 'sh /data/adb/modules/magpie/scripts/magpie.service status'
su -c 'sh /data/adb/modules/magpie/action.sh panel'
```

第二条命令应显示 `running (PID …)`。最后一条会在浏览器打开已核验的本机面板地址，不会把面板密码传给浏览器。

菜单打开后，**60 秒**不按键只会退出。如果本体可用，但模块无法监听音量键，「执行」会改为一键启停：运行中会停止，已停止会启动并尝试打开面板，状态未知则不操作。只想查状态，请用上面的 `magpie.service status` 命令。

</details>

## 接入客户端

在聊天客户端添加一个兼容 OpenAI 的供应商。地址和密钥取决于**客户端装在哪台设备上**：

| 客户端位置 | 接口地址（Base URL，默认端口） | API 密钥 |
| --- | --- | --- |
| 网关所在的手机 | `http://127.0.0.1:3425/v1` | 可填 `magpie-myapp`。通过回环地址访问时，它只是客户端标识，不是访问密码。 |
| 同一局域网的平板或电脑 | `http://<手机局域网IP>:3425/v1` | 填已启用的**网关密钥完整值**，不要填供应商的 API 密钥或面板密码。 |

如果客户端会自动补 `/v1`，就省略地址末尾的 `/v1`。只在网关手机上使用，可以[直接验证聊天](#验证聊天)。

### 从平板或电脑接入

1. 在手机的 Magpie 面板打开「网关 → 调用密钥」，创建密钥并确认已启用。也可以用手机终端命令 `su -c 'magpie gateway-key add tablet'` 创建。`tablet` 只是名称。请在创建时保存完整密钥，把它填入客户端。
2. 让两台设备连同一可信 Wi-Fi，或让平板、电脑连手机热点。如果手机处于「仅本机」模式，在「执行」菜单选 **1** 切到「局域网 API」。
3. 服务运行后选 **2 · 查看接入信息**，看「运行态」：API 应有非回环监听，管理面板应只监听回环地址。若切换时服务已停止，只会保存配置，启动后再核对。确认后，把表中的 `<手机局域网IP>` 换成手机的实际局域网地址。平板上的 `127.0.0.1` 指向平板自己。

> [!WARNING]
> 从默认配置切到局域网模式后，API 会监听 `0.0.0.0`，即所有 IPv4 接口，不只当前 Wi-Fi。HTTP 不加密，**不要把 API 或面板端口转发到公网**。用完切回「仅本机」，再用菜单 **2** 确认两个端口实际都只监听回环地址。

### 验证聊天

在实际要用的设备上刷新模型列表，选 `GET /v1/models` 返回的一个 `id`。如果用路由组，就填返回的组名。发一句 `hi`，收到模型回复才说明这条请求走通了。面板能打开、模型能列出，都不能证明供应商凭据或额度可用。

使用 Anthropic、Gemini 或命令行客户端，见[协议端点和请求示例](docs/operations.md#验证本机或局域网客户端)。

## 管理面板与模块状态页

要配置供应商、模型或网关密钥，打开 **Magpie 管理面板**：在手机的「执行」菜单选 **6 · 打开面板**。只查地址可运行 `su -c 'sh /data/adb/modules/magpie/scripts/magpie.service panel-url'`，它只输出核验过的本机地址（默认 `http://127.0.0.1:3430/`）。没有输出就[先自检](#自检与排障)，不要在猜测的地址输入密码。若面板提示输入密码，请用手机上可信的 root 文件查看器读取 `/data/adb/magpie/data/web.key`（默认路径）。这是**面板密码**，不能当客户端的 API 密钥。

在 KernelSU WebUI、WebUI-X 等宿主点「Web」，默认打开**模块首页**，可查看服务快照。点底部「日志」看最近日志。在支持 `ksu.exec` 的宿主中，点底部「存储」查看空间占用。切页会保留本次打开期间的统计结果，右上角显示上次成功统计的时间。清理后或想查看最新占用时，点「刷新」。需要配置供应商时，回首页点「核验并进入本体面板」。支持指定入口的宿主也可用 `index.html#storage` 直达存储页，`index.html#status` 仍打开首页。

快照里的 API 地址取自配置，面板地址只在生成快照时核验通过才会显示。快照超过五分钟，表示信息已过期；显示「状态未知」，表示无法核验进程。两者都不能说明服务已停止。

<p><a href="docs/panel.png"><img src="docs/previews/status.png" width="268" alt="模块状态页：运行状态和 API 接入信息"></a></p>

*旧版模块状态页的局部截图，点图可看全图。当前的状态快照不含密钥，分享日志前仍需检查。*

## Magpie 界面展示

截图仅供界面参考，版本、设置和统计数据以实际为准。**点图可看原尺寸截图。**

### 常规设置

<p align="center"><a href="docs/screenshots/general.png"><img src="docs/screenshots/previews/general.webp" width="760" alt="Magpie 常规设置：侧栏包含供应商、路由、路由组和网关，右侧可设置主题、强调色与网关模式"></a></p>

*「网关模式」决定面板显示哪些页面，不控制局域网访问。*

### 本地脱敏

<p align="center">
<a href="docs/screenshots/privacy-light.jpg"><img src="docs/screenshots/previews/privacy-light.webp" width="300" alt="浅色脱敏面板：客户端经过 Magpie 连接供应商的流向图，以及逐条请求的脱敏记录"></a>
<a href="docs/screenshots/privacy-dark.jpg"><img src="docs/screenshots/previews/privacy-dark.webp" width="300" alt="深色脱敏面板：脱敏统计、请求流向和分类筛选"></a>
</p>

*开启[本地脱敏](https://usemagpie.ai/docs/zh/masking)后，可查看请求去向和规则命中记录。未命中的正文、图片和文件数据仍会发给供应商。*

### MCP 路由与资源库

<p align="center">
<a href="docs/screenshots/mcp-light.jpg"><img src="docs/screenshots/previews/mcp-light.webp" width="300" alt="浅色 MCP 资源库：MCP 路由地址、按需加载工具和代码模式，以及已配置的服务器列表"></a>
<a href="docs/screenshots/mcp-dark.jpg"><img src="docs/screenshots/previews/mcp-dark.webp" width="300" alt="深色 MCP 资源库：路由开关和各服务器的连接状态、可用工具数"></a>
</p>

*在「资源库 → MCP 服务器」配置 [MCP 路由](https://usemagpie.ai/docs/zh/mcp-router)，服务器需自行添加。将路由地址填入客户端的 MCP 服务器设置，类型选 Streamable HTTP。不要填到模型的 Base URL 栏。*

### 关于与更新

<p align="center">
<a href="docs/screenshots/about-light.jpg"><img src="docs/screenshots/previews/about-light.webp" width="300" alt="Magpie 关于页：版本、检查间隔、更新渠道、自动下载与重启设置"></a>
<a href="docs/screenshots/about-dark.jpg"><img src="docs/screenshots/previews/about-dark.webp" width="300" alt="Magpie 关于页：本体版本、自动更新、更新渠道、下载源与更新源设置"></a>
</p>

*这里的更新渠道只针对 Magpie 网关本体，Android 模块单独通过 root 管理器更新。*

## 日常操作与配置

- **启停服务**：「执行」菜单中，**3** 重启服务，**4** 停止，**5** 启动，**7** 管理存储，**8** 退出菜单。本体文件缺失或损坏时，仍可停止已核验的旧服务；状态未知时不执行一键启停或监听切换。终端或 Tasker 请用[服务控制命令](docs/operations.md#用终端或-tasker-控制服务)。
- **控制中心磁贴**：刷入时按音量上选装，按音量下跳过并取消之前的补装请求。15 秒内不按键，原有选择不变。装好后打开磁贴应用，授予 root 权限，再到控制中心添加 **Magpie**。即使隐藏了桌面图标，也能长按磁贴打开设置。[磁贴说明](tile-app/README.md)。
- **监听地址与 DNS**：修改 `/data/adb/magpie/scripts/magpie.config`，不要改[模块模板](scripts/magpie.config)。`MAGPIE_ADDR` 设置 API 地址，`MAGPIE_WEB_ADDR` 设置面板地址，`MAGPIE_DNS` 设置 DNS 服务器。共享 API 时，把面板明确设为回环地址。配置由 **root shell** 执行，只写入可信内容，权限保持为 `0600`。修改地址或 DNS 后请重启服务。[配置说明](docs/operations.md#修改监听地址与运行参数)。
- **更新与移除**：root 管理器通过[更新通道](update.json)更新**模块**。支持[热更新的 KernelSU](docs/operations.md#kernelsu-热更新) 可以在检查通过后更换看门狗，保留网关进程或本次开机的手动停止状态。首装、CLI 或 DNS 覆盖变化、看不到挂载或无法确认接管条件时需要重启手机。**网关本体**用 `su -c 'magpie update check'` 检查更新，用 `su -c 'magpie update'` 更新。移除模块通常会保留 `/data/adb/magpie` 中的配置、密钥等数据。旧版若把数据放在 `/data/adb/modules/magpie` 下，务必[先备份并迁移，再更新或移除模块](docs/operations.md#在更新或移除模块前保留数据)。

## 自检与排障

在手机上运行十项只读自检，可对照配置地址和实际监听地址：

```sh
su -c 'sh /data/adb/modules/magpie/scripts/doctor.sh'
```

| 现象 | 检查方法 |
| --- | --- |
| 模块已安装，但网关没运行 | 先用 `install.sh status` 查本体。全新刷入后显示 `missing` 是正常的，按[首次安装](#首次安装)装本体。若本体已就绪且服务已停止，选「执行」→ **5** 启动；启动失败再看 `/data/adb/magpie/run/magpie.log`。 |
| 手机能用，平板连接超时 | 核对客户端中的手机局域网 IP 和 API 端口，再看自检 `[7/10]` 的**实际监听地址**。若 API 已有非回环监听仍超时，再查热点隔离或防火墙。 |
| 平板获取模型列表时返回 401 | 确认请求发往手机的 API 端口（默认 `3425`），再查网关密钥是否已启用。客户端要填完整值，名称、掩码和 `web.key` 都不能代替它。 |
| 能列出模型，但聊天失败 | 检查供应商登录状态、剩余额度和选用的模型 ID。若报 404，核对协议和实际请求路径，看客户端是否重复添加了 `/v1`。 |
| DNS 报错：`[::1]:53` 拒绝连接 | 看 `[8/10]` 从 `/etc/resolv.conf` 读到了哪些 DNS 服务器。首装或覆盖变化后请重启手机挂载新文件。模块不会在 53 端口运行 DNS 服务器。 |
| 状态页或磁贴显示旧状态 | 模块状态页显示的是快照，可用服务状态命令查当前状态。若是磁贴，先展开控制中心刷新，再用 `[9/10]` 检查 root 授权和应用冻结情况。 |

更多症状和日志位置见[排障指南](docs/operations.md#用自检和日志定位故障)。供应商、模型或账号本身的问题，请向 [Magpie 上游项目](https://github.com/yetone/magpie/issues)反馈。

[反馈模块问题](https://github.com/KANGKKKKKKK/magpie-magisk/issues/new/choose)时，请附设备型号、Android 版本、模块版本、root 管理器名称及版本，以及脱敏后的自检输出。**分享日志或截图前，删去 API 密钥、面板密码及含 `?k=` 的链接。**

## 开发与贡献

[开机看门狗](service.sh)监控网关，[服务控制器](scripts/magpie.service)负责启停，[安装器](scripts/install.sh)下载网关本体。[状态页](webroot/index.html)显示服务快照；[控制中心磁贴](tile-app/)可启动或停止服务。

在 Linux 上运行 `sh tests/run-all.sh`，需要 Python 3、C 编译器（`cc`）、unzip、flock、JDK（含 `keytool`）、ShellCheck、Node.js 18+、curl 和 OpenSSL。Shell 套件有 **1307 条断言**，另有 **517 条 JVM 用例**、291 个 Python 用例和 32 个 WebUI 用例。计数描述当前套件，通过情况以对应运行记录为准。这些主机测试不能代替 Android 真机验证。依赖、夹具和覆盖范围见[测试说明](tests/README.md)。

构建模块 ZIP 时，为**自己的测试签名密钥**设置 `MAGPIE_KEYSTORE` 和 `MAGPIE_KS_PASS`，或在仓库根目录放入版本和签名符合要求的 `magpie-tile.apk`，再运行 `sh build.sh dist`。全新克隆不含密钥或预签名 APK。见[磁贴构建说明](tile-app/README.md#构建)和[发布验真策略](docs/release-policy.md)。不要提交凭据，也不要把测试签名包当正式版分发。

修复问题时，请附上复现步骤和回归测试；修改文档时，请同步更新中英文。[历史发行版](https://github.com/KANGKKKKKKK/magpie-magisk/releases) · [变更记录](CHANGELOG.md) · [模块 Issues](https://github.com/KANGKKKKKKK/magpie-magisk/issues)。

Android 模块采用 [MIT 许可证](LICENSE)。[Magpie 网关](https://usemagpie.ai)单独分发，版权归上游作者所有。[DeepSeek](https://github.com/deepseek-ai) 协助了早期的脚本整理和文档撰写。

## Star 历史

[![Star History Chart](https://api.star-history.com/svg?repos=Ru1n9527/magpie-magisk&type=Date)](https://star-history.com/#Ru1n9527/magpie-magisk&Date)
