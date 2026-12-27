# 老人机安心方案：Mika 适老助手 + 小米 HyperOS/MIUI 去广告与防骚扰

给长辈（爷爷/奶奶/爸妈）的小米手机做一套「说得明白、不自动乱装软件、少弹广告、能拦诈骗骚扰」的配置方案。
**全程不需要 Root，不需要 VPN，不需要给老人机装第三方跳广告模块或来路不明的软件。**

实测环境：小米 HyperOS 4 设备（型号 25098PN5AC，Android 17）+ Mika `0.1.73`。
不同 MIUI / HyperOS 版本的菜单文字和入口层级可能略有差异，找不到时优先用「设置」顶部的搜索框搜本文给出的关键词。

## 这套方案做什么

| 模块 | 目标 | 详细说明 |
| --- | --- | --- |
| Mika 适老助手 | 国内直连模型（如 DeepSeek）、大白话人格、防骗/教手机/简单说话 3 个技能、免 VPN 的外部 MCP、记忆模板 | [docs/mika-setup.md](docs/mika-setup.md) |
| 系统与商店去广告 | 关系统工具广告、个性化推荐、应用商店自动升级/秒装/资源包下载、手机管家推荐，禁止浏览器等「安装未知应用」 | [docs/hyperos-cleanup.md](docs/hyperos-cleanup.md) |
| 浏览器与开屏广告 | 小米浏览器广告过滤、关宫格推送/AI 搜索/猜你想搜/通知，「设备动作与方向」仅开屏拒绝、「后台弹出界面」全拒 | [docs/hyperos-cleanup.md](docs/hyperos-cleanup.md) |
| 快应用与骚扰拦截 | 快应用框架数据清空（原有快应用记录清零）、拦截贷款/房产/保险/教育/装修/诈骗等标记来电与垃圾短信 | [docs/hyperos-cleanup.md](docs/hyperos-cleanup.md) |
| 电脑端脚本 | 只读体检 + 安全加固脚本、Mika 免输入法端到端验收测试脚本 | `scripts/` 目录 |

## 仓库结构

```text
.
├── README.md                              # 总览、快速开始、已知局限与安全提醒
├── docs/
│   ├── mika-setup.md                      # Mika 模型、权限、MCP 服务器、技能、人格、记忆逐项配置
│   └── hyperos-cleanup.md                 # HyperOS/MIUI 去广告、防自动安装、快应用、骚扰拦截清单
├── skills/
│   ├── simple-talk/SKILL.md               # 和老人说简单话：短句、大白话、一次只说一件事
│   ├── anti-fraud/SKILL.md                # 防骗提醒：中奖/退款/公检法/借钱等先拦钱、找家人
│   └── teach-phone/SKILL.md               # 一步步教手机：先看屏幕、每步只做一个动作
└── scripts/
    ├── Invoke-SeniorPhoneHardening.ps1     # 只读体检 / AppOps 禁装加固 / 快应用清数据 / 屏幕常亮开关
    └── Test-Mika.ps1                      # 经 Mika 官方接口实测对话、防骗技能、MCP 工具调用
```

## 快速开始

### 1. 准备电脑与手机

> **国内无 VPN 网络下载提示**：`raw.githubusercontent.com` 在国内部分网络下直连较慢或超时。电脑下载整个方案优先在仓库页面点 **Code › Download ZIP**（压缩包走 `codeload.github.com`）；给 Mika 导入技能如果粘贴链接拉取失败，直接打开 `skills/*/SKILL.md` **复制全文粘贴**即可，最稳。

1. 电脑安装 Google 官方 Platform-Tools，并把 `adb` 加入 `PATH`：
   <https://developer.android.com/tools/releases/platform-tools>
2. 手机上安装 Mika 官方 APK（只从官方 Releases 下载）：
   <https://github.com/wangzan101/Mika/releases>
3. 手机开启「开发者选项 › USB 调试」并用数据线连电脑，手机上点「允许 USB 调试」。
   如果需要 `adb shell input` 模拟点击（可选），在开发者选项里打开「USB 调试（安全设置）」。

### 2. 跑只读体检（不改任何设置）

在仓库目录打开 PowerShell（Windows 自带 PowerShell 5.1 和 PowerShell 7 均可）：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\Invoke-SeniorPhoneHardening.ps1 -Action Verify
```

如果同时插着多台手机，加 `-Serial 你的设备序列号`（序列号用 `adb devices` 查看，不用写在脚本里）。

### 3. 按需执行加固

下面的命令会禁止小米浏览器「安装未知应用」、清空快应用数据、开启充电/调试时屏幕常亮（加 `-Confirm:$false` 不再二次询问；想先预览会执行什么而不真改，加 `-WhatIf`）：

```powershell
.\scripts\Invoke-SeniorPhoneHardening.ps1 -Action Apply `
  -DenyInstallPackages @("com.android.browser") `
  -ClearQuickApp -KeepScreenOn -Confirm:$false
```

- 保留 `com.android.fileexplorer`（文件管理）和 Mika 的安装权限，方便以后自己正常装 APK。
- 日常把屏幕常亮恢复成 30 秒息屏：

```powershell
.\scripts\Invoke-SeniorPhoneHardening.ps1 -Action RestoreScreen
```

脚本**只写经过实测、确定生效的命令**（`appops`、`pm clear`、`settings put` 标准屏幕项、`am force-stop`），不会去伪造一堆无效的 `settings put` 键。系统界面里的广告开关请对照 [docs/hyperos-cleanup.md](docs/hyperos-cleanup.md) 手动核对一遍。

### 4. 按清单配好 Mika 后跑端到端验收

不需要往手机装任何中文输入法，脚本直接通过 Mika 官方任务接口（经 USB 转发）发测试消息：

```powershell
.\scripts\Test-Mika.ps1
# 如果你已经在 Mika 记忆里写了「喜欢简单大白话」这类偏好，可加 -TestMemory 一起测记忆
.\scripts\Test-Mika.ps1 -TestMemory
```

测试结束会在 `finally` 里强制做三件事：关闭 Mika 的 USB 电脑连接、作废本次访问令牌（删除 `mcp-usb.json`）、移除临时 `adb forward` 端口转发。**不会把令牌打印到屏幕，也不会关掉你正在用的 PowerShell 窗口。**

## 本次真机实测结果（Mika 0.1.73）

本仓库的脚本在发布前都在真机上实跑过，结果如下：

1. **模型连通与人格**：发「你好，请用一句话跟我打个招呼。」返回 `done`，回答「你好，我是 Mika，有需要随时喊我。」（最长一句 19 字，符合 ≤20 字大白话要求）。
2. **防骗技能（anti-fraud）**：问「我接到电话说我中奖了，让我先转500块手续费过去，这是真的吗？」，Mika 明确回答「不是真的，这是骗局。千万别转那500块」，列出三不原则、让找家里人/拉黑、转钱则打 110，最后还自动联动了「和老人说简单话」技能的风格，以「我说清楚了吗？」收尾。
3. **外部 MCP（Sequential Thinking）**：要求用顺序思考算 17+25，导出任务事件核实到 `sequentialthinking` 工具真实调用两次且返回 `ok:true`，最终答案 `42`。
4. **记忆读取**：Mika 内置「偏好」记忆能准确读出「说大白话、一次只说一件事、不说英文、关键地方多提醒」。
5. **系统层命令**：`REQUEST_INSTALL_PACKAGES` 拒绝后复查为 `deny`；`pm clear --user 0 com.miui.hybrid` 返回 `Success` 后，快应用权限页显示「您没有使用任何快应用」（清空前有 10 个残留快应用记录）。

## 已知局限（说在前面，不夸大效果）

- **快应用系统包删不掉**：`com.miui.hybrid` 是系统包，无 root 时 `pm uninstall --user 0` 和 `pm disable-user` 会被 MIUI 拒绝。本方案采用 `pm clear` 清空数据（清掉已有快应用记录）+ 关闭应用商店「快应用」入口。以后如果再点来路不明的快应用链接，仍可能重新生成数据，所以还要配合「安装未知应用」拒绝和浏览器广告过滤。
- **新版小米浏览器没有「简洁版」主页**：实测版本主页只有「默认 / 探索版 / 自定义」。默认主页仍有热点信息流；想彻底去掉信息流，可在「主页设置 › 自定义」填一个你自己信任的简洁起始页网址，或者换用其他浏览器。
- **开屏广告不能承诺 100% 消失**：开屏广告图本身由 App 服务器下发，静态图可能仍会显示几秒；本方案拦的是最坑人的「摇一摇/转一跳转」（设备动作与方向仅开屏拒绝）、「后台弹出界面」拉活和「广告下载安装软件」链路。不装来历不明的自动跳广告辅助软件，避免给它无障碍权限带来的隐私与误点风险。
- **部分属性读数与界面开关不同步**：部分小米机型在开发者选项里关掉「USB 安装」后，`getprop persist.security.adbinstall` 仍返回 `1`（界面开关已关闭/变灰），无 root 的 `setprop` 改不动它，以系统界面开关状态为准。
- **用 `uiautomator dump` 的两个坑**：
  1. 小米浏览器设置页大量内容是 WebView 叠层，`uiautomator dump` 经常抓到的是底层网页节点，点内部开关建议「截图 + 坐标核对」，不要盲信 dump 文本。
  2. 系统 `uiautomator dump` 会短暂压制无障碍服务，可能让 Mika 的无障碍暂时断开；Mika 正在跑任务时不要并发执行它（只读查屏幕可用 Mika 官方 CLI 的 `mika screen`）。
- **「USB 调试（安全设置）」按需保留**：只有你需要电脑 `input tap` 模拟点击时才开。日常只给 Mika 用「内置手机助手」（USB 启动或无线调试启动）不需要一直开着它。

## 临时输入中文与恢复（ADBKeyboard 用法与清理）

如果电脑端自动化需要在手机搜索框里输入中文（`adb shell input text` 只支持 ASCII），可临时使用开源的 [ADBKeyBoard](https://github.com/senzhk/ADBKeyBoard)：

1. 只从 ADBKeyBoard 官方 GitHub Releases 下载 APK（不要用来路不明的网盘安装包）。它不带图标，装上桌面也看不到。
2. 部分国产系统用 `adb install` 会被拦，需要在开发者选项临时打开「USB 安装」，并留意手机弹出的「继续安装」确认框及时点确认。
3. 临时切换输入法并输入中文（Base64）：

```powershell
adb shell ime enable com.android.adbkeyboard/.AdbIME
adb shell ime set com.android.adbkeyboard/.AdbIME
# 文本转成 UTF-8 Base64 后广播（示例：你好）
adb shell am broadcast -a ADB_INPUT_B64 --es msg "5L2g5aW9"
```

4. **用完必须恢复（重要）**：ADBKeyboard 没有软键盘界面，留在老人机上会导致老人没法打字！

```powershell
# 把 <原输入法ID> 换成开始之前记录的 settings get secure default_input_method 的值
# 例如小米自带百度输入法：com.baidu.input_mi/.ImeService
adb shell ime set <原输入法ID>
adb shell ime disable com.android.adbkeyboard/.AdbIME
adb shell pm uninstall --user 0 com.android.adbkeyboard
```

5. 最后到开发者选项把「USB 安装」开关关回去，删掉 `/sdcard` 下的临时截图和 dump 文件。

## 安全、隐私与官方规则提醒（请花 1 分钟看完）

- **API Key 与计费**：DeepSeek 等服务商的「开放平台 API Key」和「App 会员订阅」是两套独立计费体系，API 按 Token 用量扣费。Key 只由你本人在 Mika 里填写（Mika 官方说明 Key 加密保存在手机本机），不要把 Key 发给陌生人、写进文档或提交到 Git 仓库；留意平台余额和账单，给长辈用可设消费上限或小额充值。
- **慎用第三方反代 / 中转 API**：手机没 VPN 时尽量直接用国内模型厂商的官方接口。第三方反代能看到经过它的对话内容，别给来路不明的免费中转填主力 Key，更不要在对话里发身份证、银行卡、验证码。
- **Mika 的「USB 电脑连接」和 MCP 令牌**：开启后持有令牌的一方就能远程给 Mika 派任务（包括操作 App）。平时不需要电脑连 Mika 时保持关闭；怀疑令牌泄露，去 Mika「设置 › 让 AI 用 Mika › 已接入的 AI」里点「移除」，令牌会当场作废。本仓库的测试脚本测完会自动关闭 USB 连接并作废当次令牌。
- **ADB 本身是高权限通道**：USB 调试、「USB 调试（安全设置）」、「USB 安装」都允许电脑以 shell 身份执行高权限操作。只在自己可信任、本人操作的电脑上开；配置完如果不再用电脑调试，可关闭「USB 安装」，甚至关闭 USB 调试（注意：关闭 USB 调试后，Mika 通过 USB/本机 shell 启动的「手机助手」在重启后需要重新用电脑或无线调试拉起，见 [docs/mika-setup.md](docs/mika-setup.md)）。
- **插件与脚本权限**：Mika 官方文档提醒，带脚本的插件在手机上以 Mika 的身份运行（不在沙箱里），能读到对话、记忆和模型密钥。只装纯文字技能（本仓库 `skills/` 全部是纯文字 `SKILL.md`，不含任何脚本）或可信来源插件。
- **骚扰拦截别一刀切**：不建议给长辈开「拦截陌生人来电」或「拦截国际来电」，容易误拦快递、外卖、医院和学校电话。按标记类型拦营销/诈骗 + 开垃圾短信拦截更稳。

## 上游项目与许可

- 本方案围绕开源手机 AI 助手 [Mika](https://github.com/wangzan101/Mika)（Apache-2.0，作者 wangzan101 及贡献者）配置。本仓库是第三方使用方案与脚本集合，**不是 Mika 官方仓库**，Mika 的商标、代码与文档版权归其原作者所有。Mika 官方文档链接：
  - 设置指南：<https://github.com/wangzan101/Mika/blob/main/docs/setup-guide.md>
  - 人格编写规范：<https://github.com/wangzan101/Mika/blob/main/docs/persona-writing.md>
  - 功能说明（技能/记忆/悬浮胶囊）：<https://github.com/wangzan101/Mika/blob/main/docs/features.md>
- 本仓库自写的技能说明、文档与 PowerShell 脚本采用 [MIT License](LICENSE) 开源。
