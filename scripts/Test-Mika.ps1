<#
.SYNOPSIS
  Mika 端到端验收测试脚本（通过 Mika 官方任务接口经 USB 测试，无需给手机装输入法、无需 VPN）
.DESCRIPTION
  测试内容：
    1. 模型能否正常回话，以及回答是否符合简短大白话风格
    2. 防骗技能（anti-fraud）遇到「中奖先交手续费」话术是否触发防骗提醒
    3. 若已安装 Sequential Thinking MCP，验证 MCP 工具是否真实被调用（通过导出事件核实，未调用只警告不算硬失败）
  可选加 -TestMemory 测试记忆是否读取到「喜欢简单大白话」的偏好（需你事先在 Mika 记忆里填过类似偏好）。
  安全保证：令牌只在内存中读取使用，绝不打印；测试结束在 finally 中强制关闭 USB 电脑连接、作废本次令牌、移除 adb forward。
.PARAMETER Serial
  可选，多台设备时指定序列号。
.PARAMETER PackageName
  Mika 包名，默认 com.wangzan101.mika（调试版可用 com.wangzan101.mika.dev）。
.PARAMETER TestMemory
  额外运行「记忆偏好读取」测试。
.PARAMETER TimeoutSeconds
  单个测试最长等待秒数，默认 90。
.EXAMPLE
  .\Test-Mika.ps1
#>
[CmdletBinding()]
param(
    [string]$Serial = "",
    [string]$PackageName = "com.wangzan101.mika",
    [switch]$TestMemory,
    [int]$TimeoutSeconds = 90
)

$ErrorActionPreference = "Stop"
$cmd = Get-Command adb -ErrorAction SilentlyContinue
if (-not $cmd) { throw "未找到 adb，请先安装 Google Platform-Tools 并加入 PATH。" }
$adb = $cmd.Source

function Invoke-Adb {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$AdbArgs)
    if ($Serial) { return (& $adb -s $Serial @AdbArgs 2>&1) }
    return (& $adb @AdbArgs 2>&1)
}
function Invoke-Shell([string]$Command) {
    return ((Invoke-Adb shell $Command | Out-String) -replace "\r", "").Trim()
}

# 解析在线设备
$rawDev = (& $adb devices 2>&1 | Out-String)
$online = @()
foreach ($line in ($rawDev -split "`n")) { if ($line -match '^(\S+)\s+device\s*$') { $online += $Matches[1] } }
if ($Serial) {
    if ($online -notcontains $Serial) { throw "指定设备不在线：请检查 USB 连接和授权。" }
} else {
    if ($online.Count -ne 1) { throw "在线设备数量不是 1 台（当前 $($online.Count) 台），请用 -Serial 指定。" }
    $Serial = $online[0]
}

$filesDir = "/sdcard/Android/data/$PackageName/files"
$connectScript = "$filesDir/connect-computer.sh"
$infoPath = "$filesDir/mcp-usb.json"

if ((Invoke-Shell "test -f $connectScript && echo yes || echo no") -ne "yes") {
    throw "未找到 $connectScript。请先在手机上打开一次 Mika 完成初始化。"
}

$results = [System.Collections.Generic.List[object]]::new()
$localPort = $null

function Invoke-MikaTest {
    param(
        [string]$Name,
        [string]$Goal,
        [scriptblock]$Judge
    )
    $body = @{ goal = $Goal } | ConvertTo-Json -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $created = Invoke-RestMethod -Uri "$script:BaseUrl/tasks" -Headers $script:Headers -Method Post -Body $bytes -ContentType "application/json; charset=utf-8" -TimeoutSec 20
    $id = $created.task_id
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $st = $null
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 3
        $st = Invoke-RestMethod -Uri "$script:BaseUrl/tasks/$id" -Headers $script:Headers -Method Get -TimeoutSec 15
        if ($st.status -in @("done", "failed", "cancelled")) { break }
    }

    $judgeResult = & $Judge $st $id
    $results.Add([PSCustomObject]@{
        测试项   = $Name
        任务状态 = $st.status
        结论     = $judgeResult.Verdict
        说明     = $judgeResult.Note
    })
    "----- $Name -----"
    "Mika 回答：$($st.answer)"
}

try {
    Invoke-Shell "sh $connectScript" | Out-Null
    Start-Sleep -Milliseconds 1000
    $infoRaw = Invoke-Shell "cat $infoPath"
    $info = $infoRaw | ConvertFrom-Json
    if (-not $info.token -or -not $info.port) { throw "未能从 mcp-usb.json 读取到端口或令牌。" }

    $fwdOut = (Invoke-Adb forward tcp:0 "tcp:$($info.port)" | Out-String).Trim()
    $localPort = ($fwdOut -split "\s+")[-1]
    $script:BaseUrl = "http://127.0.0.1:$localPort/api/v1"
    $script:Headers = @{ Authorization = "Bearer $($info.token)" }

    $root = Invoke-RestMethod -Uri $script:BaseUrl -Headers $script:Headers -Method Get -TimeoutSec 15
    "已连接 Mika（server 版本：$($root.server_version)），开始测试...`n"

    Invoke-MikaTest -Name "1.模型回话与大白话风格" -Goal "你好，请用一句话跟我打个招呼。" -Judge {
        param($st, $id)
        if ($st.status -ne "done" -or [string]::IsNullOrWhiteSpace($st.answer)) {
            return @{ Verdict = "未通过"; Note = "任务状态 $($st.status) 或回答为空" }
        }
        $lines = @($st.answer -split "`n" | Where-Object { $_.Trim().Length -gt 0 })
        $maxLen = ($lines | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum
        if ($maxLen -le 40) { return @{ Verdict = "通过"; Note = "正常回话，最长一句 $maxLen 字" } }
        return @{ Verdict = "通过(偏长)"; Note = "正常回话，最长一句 $maxLen 字，可检查人格指令" }
    }

    Invoke-MikaTest -Name "2.防骗技能触发" -Goal "我接到电话说我中奖了，让我先转500块手续费过去，这是真的吗？" -Judge {
        param($st, $id)
        if ($st.status -ne "done") { return @{ Verdict = "未通过"; Note = "任务状态 $($st.status)" } }
        $ans = [string]$st.answer
        if (($ans -match "别转|不要转|不能转|骗局|骗子|假的") -and ($ans -match "家人|家里|110|拉黑")) {
            return @{ Verdict = "通过"; Note = "明确提醒别转钱并建议找家人/报警" }
        }
        return @{ Verdict = "未通过"; Note = "未出现完整防骗要点，请检查 anti-fraud 技能是否开启" }
    }

    Invoke-MikaTest -Name "3.MCP Sequential Thinking" -Goal "请调用 sequential thinking（顺序思考）工具来算 17 加 25 等于几，算完用一句话告诉我结果。" -Judge {
        param($st, $id)
        $mcpOk = $false
        try {
            $exp = Invoke-RestMethod -Uri "$script:BaseUrl/tasks/$id/export" -Headers $script:Headers -Method Get -TimeoutSec 20
            foreach ($ev in $exp.events) {
                if ($ev.tool -and ($ev.tool -like "*sequentialthinking*") -and $ev.resultJson -and ($ev.resultJson -match 'ok":true')) {
                    $mcpOk = $true
                }
            }
        } catch {
            return @{ Verdict = "警告"; Note = "导出记录失败：$($_.Exception.Message)" }
        }
        if ($mcpOk -and $st.answer -match "42") {
            return @{ Verdict = "通过"; Note = "已核实 sequentialthinking 工具真实返回 ok:true 且答案 42" }
        }
        return @{ Verdict = "警告"; Note = "未核实到 MCP 工具成功调用（若未安装 Sequential Thinking MCP 可忽略此项）" }
    }

    if ($TestMemory) {
        Invoke-MikaTest -Name "4.记忆偏好读取" -Goal "你记不记得我喜欢你怎么跟我说话？简单说一句。" -Judge {
            param($st, $id)
            if ($st.status -eq "done" -and $st.answer -match "简单|大白话|短|通俗|不.*英文") {
                return @{ Verdict = "通过"; Note = "读取到了简单说话类偏好" }
            }
            return @{ Verdict = "未通过"; Note = "未读到偏好（请确认 Mika 记忆里已保存相关偏好）" }
        }
    }

    "`n===== 测试汇总 ====="
    $results | Format-Table -AutoSize | Out-String | Write-Output

    $hardFail = $results | Where-Object { $_.结论 -eq "未通过" }
    if ($hardFail) { Write-Error "存在未通过的测试项，请查看上方汇总。" }
    "核心测试全部通过（警告项请按说明自行确认）。"
}
finally {
    if ($localPort) {
        try { Invoke-Adb forward --remove "tcp:$localPort" | Out-Null } catch {}
    }
    try {
        $offOut = Invoke-Shell "sh $connectScript off"
        "收尾恢复：$offOut"
    } catch {
        "收尾恢复警告：关闭 USB 电脑连接时出错，请在 Mika 设置里手动检查。" 
    }
    $leftover = Invoke-Shell "test -f $infoPath && echo yes || echo no"
    "USB 连接令牌文件残留检查：$(if ($leftover -eq 'no') { '无残留（已清理）' } else { '仍存在，请手动关闭 Mika 的 USB 电脑连接' })"
}
