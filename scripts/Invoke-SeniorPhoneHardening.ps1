<#
.SYNOPSIS
  小米 HyperOS / MIUI 老人机去广告加固与体检脚本（无需 root、无需 VPN）
.DESCRIPTION
  只执行经过实测、确定生效的 ADB 命令，不伪造未经验证的 settings 写入。
  系统界面内的开关（系统工具广告、设备动作与方向、后台弹出界面、骚扰拦截等）请按 docs/hyperos-cleanup.md 手动关闭。
.PARAMETER Serial
  可选，多台手机同时连接时指定设备序列号（adb devices 第一列）。只有一台在线设备时可省略。
.PARAMETER Action
  Verify（默认，只读体检，不改任何东西）/ Apply（执行加固）/ RestoreScreen（恢复屏幕超时与充电唤醒默认值）
.PARAMETER DenyInstallPackages
  Apply 时要禁止「安装未知应用」的包名列表，默认只禁止小米浏览器 com.android.browser。
  请保留文件管理器（com.android.fileexplorer），方便以后正常安装 APK。
.PARAMETER ExtraCheckPackages
  Verify 时额外要检查「安装未知应用」权限的包名列表。
.PARAMETER ClearQuickApp
  Apply 时同时清空快应用服务框架数据并停止它（注意：清空快应用使用记录，不会卸载系统包本身）。
.PARAMETER KeepScreenOn
  Apply 时同时开启屏幕常亮（息屏超时拉到最大 + 充电保持唤醒），方便插线调试。
.EXAMPLE
  .\Invoke-SeniorPhoneHardening.ps1 -Action Verify
.EXAMPLE
  .\Invoke-SeniorPhoneHardening.ps1 -Action Apply -DenyInstallPackages com.android.browser,com.ss.android.yumme.video -ClearQuickApp -KeepScreenOn
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Serial = "",
    [ValidateSet("Verify", "Apply", "RestoreScreen")]
    [string]$Action = "Verify",
    [string[]]$DenyInstallPackages = @("com.android.browser"),
    [string[]]$ExtraCheckPackages = @(),
    [switch]$ClearQuickApp,
    [switch]$KeepScreenOn
)

$ErrorActionPreference = "Stop"

$script:AdbPath = $null
$cmd = Get-Command adb -ErrorAction SilentlyContinue
if (-not $cmd) {
    throw "未找到 adb。请先安装 Google Platform-Tools 并加入 PATH：https://developer.android.com/tools/releases/platform-tools"
}
$script:AdbPath = $cmd.Source

function Invoke-Adb {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$AdbArgs)
    if ($Serial) {
        $out = & $script:AdbPath -s $Serial @AdbArgs 2>&1
    } else {
        $out = & $script:AdbPath @AdbArgs 2>&1
    }
    return $out
}

function Invoke-Shell([string]$Command) {
    $out = Invoke-Adb shell $Command
    return (($out | Out-String) -replace "\r", "").Trim()
}

function Initialize-Device {
    $raw = (& $script:AdbPath devices 2>&1 | Out-String)
    $online = @()
    foreach ($line in ($raw -split "`n")) {
        if ($line -match '^(\S+)\s+device\s*$') { $online += $Matches[1] }
    }
    if ($Serial) {
        if ($online -notcontains $Serial) { throw "指定设备当前不在线或 USB 调试未授权（请检查手机弹窗与 adb devices）。" }
    } else {
        if ($online.Count -eq 0) { throw "没有检测到在线手机。请连接数据线、开启 USB 调试并确认授权弹窗。" }
        if ($online.Count -gt 1) { throw "检测到多台在线设备，请用 -Serial 指定要操作哪一台。" }
        $script:Serial = $online[0]
    }
    Invoke-Shell "echo ok" | Out-Null
}

function Get-InstallAppOp([string]$Pkg) {
    $exists = Invoke-Shell "pm path $Pkg"
    if ([string]::IsNullOrWhiteSpace($exists)) { return "未安装" }
    $op = Invoke-Shell "cmd appops get $Pkg REQUEST_INSTALL_PACKAGES"
    if ($op -match "allow") { return "允许安装（allow）" }
    if ($op -match "deny") { return "已拒绝（deny）" }
    if ($op -match "ignore") { return "忽略（ignore）" }
    return $op
}

Initialize-Device
"目标设备已连接（序列号尾号：****$($Serial.Substring([Math]::Max(0, $Serial.Length - 4)))）"

if ($Action -eq "Verify") {
    $model = Invoke-Shell "getprop ro.product.model"
    $android = Invoke-Shell "getprop ro.build.version.release"
    $rom = Invoke-Shell "getprop ro.build.version.incremental"
    $ime = Invoke-Shell "settings get secure default_input_method"
    $adbImeInstalled = -not [string]::IsNullOrWhiteSpace((Invoke-Shell "pm list packages com.android.adbkeyboard"))
    $timeout = Invoke-Shell "settings get system screen_off_timeout"
    $stayOn = Invoke-Shell "settings get global stay_on_while_plugged_in"
    $powerDump = Invoke-Shell "dumpsys power"
    $wakefulness = "unknown"
    if ($powerDump -match "mWakefulness=(\w+)") { $wakefulness = $Matches[1] }
    $hybrid = -not [string]::IsNullOrWhiteSpace((Invoke-Shell "pm list packages com.miui.hybrid"))
    $tcpPort = Invoke-Shell "getprop service.adb.tcp.port"
    $usbInput = Invoke-Shell "getprop persist.security.adbinput"
    $usbInstall = Invoke-Shell "getprop persist.security.adbinstall"
    $mikaVer = (Invoke-Shell "dumpsys package com.wangzan101.mika | grep versionName | head -1") -replace ".*versionName=", ""
    if ($mikaVer) { $mikaVer = $mikaVer.Trim() } else { $mikaVer = "未安装 Mika" }

    "`n===== 只读体检报告（未修改任何设置）====="
    "设备型号 / 系统      : $model / Android $android ($rom)"
    "屏幕状态             : $wakefulness（息屏超时=$timeout ms，充电保持唤醒=$stayOn）"
    "当前默认输入法       : $ime"
    if ($adbImeInstalled) {
        "[提醒] 检测到临时输入法 ADBKeyboard 仍安装在手机上，老人机建议用后卸载。"
    } else {
        "ADBKeyboard          : 未安装（正常）"
    }
    "Mika 版本            : $mikaVer"
    "快应用框架包         : $(if ($hybrid) { '存在（系统包无 root 不可卸载，可用 -ClearQuickApp 清数据）' } else { '不存在/已移除' })"
    "网络 ADB 端口属性    : '$tcpPort'$(if ($tcpPort -and $tcpPort -ne '-1') { '（非空，若非本人开启无线调试请留意）' })"
    "USB 模拟点击属性     : persist.security.adbinput=$usbInput"
    "USB 安装属性         : persist.security.adbinstall=$usbInstall（部分机型界面开关已关但属性仍显示 1，以系统界面开关为准）"

    "`n----- 「安装未知应用」权限（appops）-----"
    $checkList = @($DenyInstallPackages + @("com.android.fileexplorer", "com.wangzan101.mika") + $ExtraCheckPackages) | Select-Object -Unique
    foreach ($pkg in $checkList) {
        "{0,-32} : {1}" -f $pkg, (Get-InstallAppOp $pkg)
    }
    "`n说明：系统工具广告、个性化广告推荐、设备动作与方向（仅开屏拒绝）、后台弹出界面、骚扰拦截、"
    "应用商店/手机管家/浏览器内部开关无法靠通用 settings 键可靠写入，请按 docs/hyperos-cleanup.md 逐项核对。"
    return
}

if ($Action -eq "Apply") {
    if (-not $PSCmdlet.ShouldProcess("手机 $Serial", "禁止指定应用的安装未知应用权限并应用所选加固项")) {
        "已取消操作。"; return
    }

    "`n===== 开始执行加固 ====="
    foreach ($pkg in $DenyInstallPackages) {
        $installed = Invoke-Shell "pm path $pkg"
        if ([string]::IsNullOrWhiteSpace($installed)) {
            "跳过未安装的应用：$pkg"
            continue
        }
        Invoke-Shell "cmd appops set $pkg REQUEST_INSTALL_PACKAGES deny" | Out-Null
        $after = Get-InstallAppOp $pkg
        "[AppOps] $pkg -> $after"
    }

    if ($ClearQuickApp) {
        $hybridInstalled = Invoke-Shell "pm path com.miui.hybrid"
        if ($hybridInstalled) {
            $clearOut = Invoke-Shell "pm clear --user 0 com.miui.hybrid"
            Invoke-Shell "am force-stop com.miui.hybrid" | Out-Null
            "[快应用] 清空数据结果：$clearOut（系统包保留，原有快应用记录已清除）"
        } else {
            "[快应用] 未检测到 com.miui.hybrid，跳过。"
        }
    }

    if ($KeepScreenOn) {
        Invoke-Shell "settings put system screen_off_timeout 2147483647" | Out-Null
        Invoke-Shell "settings put global stay_on_while_plugged_in 7" | Out-Null
        "[屏幕] 已开启息屏超时拉满 + 充电保持唤醒（恢复日常请运行 -Action RestoreScreen）"
    }

    "`n完成。仍建议手动核对以下系统界面开关（脚本不伪造写入）："
    "1. 设置搜索「系统广告」 -> 关闭「系统工具广告」；个性化广告推荐关闭。"
    "2. 设置搜索「获取设备动作与方向」 -> 右上角更多 -> 全部仅开屏时拒绝。"
    "3. 设置搜索「后台弹出界面」 -> 全部拒绝。"
    "4. 应用商店与手机管家的推荐/自动升级开关（详见 docs/hyperos-cleanup.md）。"
    return
}

if ($Action -eq "RestoreScreen") {
    if (-not $PSCmdlet.ShouldProcess("手机 $Serial", "恢复息屏超时为 30 秒并关闭充电保持唤醒")) {
        "已取消操作。"; return
    }
    Invoke-Shell "settings put system screen_off_timeout 30000" | Out-Null
    Invoke-Shell "settings put global stay_on_while_plugged_in 0" | Out-Null
    "已恢复：screen_off_timeout=$((Invoke-Shell 'settings get system screen_off_timeout'))，stay_on_while_plugged_in=$((Invoke-Shell 'settings get global stay_on_while_plugged_in'))"
}
