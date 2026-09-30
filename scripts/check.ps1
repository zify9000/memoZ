# memoZ skill: .memoZ/ 记忆体系的内容层机器校验（Windows 版，与 scripts/check.sh 语义一致）。
#
# 用法: powershell -File check.ps1 [项目根目录]（默认当前目录）
# 退出码: 0 = 无发现；1 = 有发现（逐条 WARN 输出）或 .memoZ/ 缺失
param(
    [string]$Root = "."
)
$ErrorActionPreference = "Stop"

$Memo = Join-Path $Root ".memoZ"
$SkillDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# 阈值与 SKILL.md 健康线保持一致，调阈值只改这里（与 check.sh 同步修改）
$ImplWarn = 40       # impl 行数提醒线（自查：是否复述代码/混职责；单职责超线可接受）
$ImplHard = 60       # impl 行数强提示线（疑似超职责，拆分或说明理由）
$ArchLines = 60       # ARCHITECTURE 一页
$ProgressDoing = 4    # PROGRESS"进行中"条数上限
$PendingMerge = 4     # "待合并"堆积告警线
$ImplFiles = 12       # impl 文件总数告警线
$StaleDays = 30       # 体检超期 / 草稿老化天数

$script:Findings = 0
function Warn([string]$Msg) { Write-Output "WARN: $Msg"; $script:Findings++ }

if (-not (Test-Path $Memo -PathType Container)) {
    Write-Output "MISSING: $Memo 不存在（记忆体系未初始化或仍是旧版根目录布局，请先迁移到 .memoZ/）"
    exit 1
}

# 1. AGENTS.md 章节一致性（复用 sync.ps1 -Check，不重复实现）
& (Join-Path $SkillDir "sync.ps1") -Check $Root | Out-Null
if ($LASTEXITCODE -ne 0) {
    Warn "AGENTS.md 章节缺失/被篡改/过期 → 重跑 sync.ps1 同步"
}

# 提取 INDEX.md 的局部区块：主题词表 / 决策区（## 决策 与 ## 归档区 之间）/ 归档区（## 归档区 之后）。
# 决策区与归档区都有「| 编号」行，必须分区块解析，否则互相误报。
$DecisionDir = Join-Path $Memo "decision"
$Index = Join-Path $DecisionDir "INDEX.md"
$adrFiles = @()
$flatFiles = @()
$archFiles = @()          # 全部档案文件（相对 archive/ 的路径 -> 然后转绝对）
$vocab = @()
$decisionLines = @()      # 决策区块文本行
$archiveLines = @()       # 归档区块文本行
if (Test-Path $Index) {
    $indexLines = Get-Content $Index -Encoding UTF8
    $inVocab = $false
    $inDecision = $false
    $inArchive = $false
    foreach ($line in $indexLines) {
        if ($line -match '^## 主题词表') { $inVocab = $true; $inDecision = $false; $inArchive = $false; continue }
        if ($line -match '^## 决策') { $inVocab = $false; $inDecision = $true; $inArchive = $false; continue }
        if ($line -match '^## 归档区') { $inVocab = $false; $inDecision = $false; $inArchive = $true; continue }
        if ($line -match '^## ') { $inVocab = $false; $inDecision = $false; $inArchive = $false }
        if ($inVocab -and $line.Trim() -ne '' -and $line -notmatch '^（') {
            $vocab += ($line -split '/' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        }
        if ($inDecision) { $decisionLines += $line }
        if ($inArchive) { $archiveLines += $line }
    }
}

# 2. decision/：活跃 ADR 落盘布局（ADR 按主题词表分类落盘 decision/<主题>/NNNN-标题.md）
if (Test-Path $DecisionDir -PathType Container) {
    $flatFiles = @(Get-ChildItem $DecisionDir -File -Filter "*.md" | Where-Object { $_.Name -match '^\d{4}' })
    foreach ($f in $flatFiles) {
        Warn "decision/$($f.Name) 仍是平铺旧布局 → 按其主题字段移入 decision/<主题>/（编号不变，INDEX.md 无需改）"
    }
    foreach ($d in @(Get-ChildItem $DecisionDir -Directory | Where-Object { $_.Name -ne 'archive' })) {
        if ($vocab.Count -gt 0 -and -not ($vocab -contains $d.Name)) {
            Warn "decision/$($d.Name)/ 不在 INDEX.md 主题词表中 → 不自造文件夹：先登记词表，或改用已有主题"
        }
        $files = @(Get-ChildItem $d.FullName -File -Filter "*.md" | Where-Object { $_.Name -match '^\d{4}' })
        if ($files.Count -eq 0) {
            Warn "decision/$($d.Name)/ 是空文件夹 → 主题文件夹按需创建，空的删掉"
        }
        foreach ($f in $files) {
            $adrFiles += $f
            $topicField = $null
            foreach ($line in (Get-Content $f.FullName -Encoding UTF8)) {
                $tm = [regex]::Match($line, '^[- ]*主题[:：]\s*(\S.*?)\s*$')
                if ($tm.Success) { $topicField = $tm.Groups[1].Value; break }
            }
            if (-not $topicField) {
                Warn "decision/$($d.Name)/$($f.Name) 缺主题字段 → 补上（主题必须取自词表，且等于所在文件夹名）"
            } elseif ($topicField -ne $d.Name) {
                Warn "decision/$($d.Name)/$($f.Name) 主题字段「$topicField」与所在文件夹不一致 → 移入 decision/$topicField/ 或改主题字段"
            }
        }
    }
}

# 3. decision/：决策区 INDEX ↔ 活跃 ADR 互查（只扫 ## 决策 区块）
if (Test-Path $Index) {
    foreach ($f in $adrFiles) {
        $n = ([regex]::Match($f.Name, '^\d+')).Value
        if (-not ($decisionLines | Select-String -Pattern "^\|\s*$n " -Quiet)) {
            Warn "decision/$($f.Directory.Name)/$($f.Name) 未登记 INDEX.md 决策区（漏登记）"
        }
    }
    foreach ($line in $decisionLines) {
        $m = [regex]::Match($line, '^\|\s*(\d{4}) ')
        if ($m.Success) {
            $n = $m.Groups[1].Value
            # 平铺旧布局的文件也算存在（迁移期只报布局 WARN，不叠加幽灵条目）
            $hit = @($adrFiles | Where-Object { $_.Name -like "$n-*" }) + @($flatFiles | Where-Object { $_.Name -like "$n-*" })
            if ($hit.Count -eq 0) {
                Warn "INDEX.md 决策区行 $n 无对应 ADR 文件（幽灵条目）"
            }
        }
    }
} else {
    Warn "decision/INDEX.md 缺失"
}

# 4. 归档区（archive/）：布局 + INDEX 归档区 ↔ 档案文件互查
#    规范：archive/<主题>/<原编号>.md，文件名即原编号（4 位数字）；正文首行保留 # ADR-NNNN: 标题。
$ArchiveDir = Join-Path $DecisionDir "archive"
if (Test-Path $ArchiveDir -PathType Container) {
    # 4a. 平铺残留：archive 根不应有任何 .md
    foreach ($f in @(Get-ChildItem $ArchiveDir -File -Filter "*.md")) {
        Warn "archive 根仍有平铺残留 $($f.Name) → 按原主题移入 archive/<主题>/<原编号>.md"
    }
    # 4b. 按主题子目录
    foreach ($d in @(Get-ChildItem $ArchiveDir -Directory)) {
        if ($vocab.Count -gt 0 -and -not ($vocab -contains $d.Name)) {
            Warn "archive/$($d.Name)/ 不在 INDEX.md 主题词表中 → 归档也应按主题归位，不自造文件夹"
        }
        $files = @(Get-ChildItem $d.FullName -File -Filter "*.md")
        if ($files.Count -eq 0) {
            Warn "archive/$($d.Name)/ 是空文件夹 → 空的删掉"
        }
        foreach ($f in $files) {
            if ($f.Name -notmatch '^\d{4}\.md$') {
                Warn "archive/$($d.Name)/$($f.Name) 文件名必须是 <原编号>.md（如 0017.md），便于 INDEX 归档区映射查找"
                continue
            }
            $archFiles += $f
            $n = $f.BaseName
            $first = (Get-Content $f.FullName -Encoding UTF8 -TotalCount 1)
            if ($first -notmatch "^#\s*ADR-$n[:：]") {
                Warn "archive/$($d.Name)/$($f.Name) 正文首行未保留原编号标题 # ADR-${n}:（映射查找会断）"
            }
        }
    }
    # 4c. INDEX 归档区 ↔ 档案文件互查
    if (Test-Path $Index -and $archiveLines.Count -gt 0) {
        foreach ($f in $archFiles) {
            $n = $f.BaseName
            if (-not ($archiveLines | Select-String -Pattern "^\|\s*$n " -Quiet)) {
                Warn "archive/$($f.Directory.Name)/$($f.Name) 未登记 INDEX.md 归档区（漏登记）"
            }
        }
        foreach ($line in $archiveLines) {
            $m = [regex]::Match($line, '^\|\s*(\d{4}) ')
            if ($m.Success) {
                $n = $m.Groups[1].Value
                if (-not @($archFiles | Where-Object { $_.BaseName -eq $n })) {
                    Warn "INDEX.md 归档区行 $n 无对应档案文件（幽灵条目）"
                }
            }
        }
    }
}
if (-not (Test-Path $ArchiveDir) -and (Test-Path $Index) -and $archiveLines.Count -gt 0) {
    Warn "INDEX.md 存在归档区，但 decision/archive/ 目录不存在 → 归档区与文件系统对不上"
}

# 5. decision/：草稿老化（LastWriteTime 超 StaleDays，提醒用户核对——理由必须人来核）
foreach ($f in $adrFiles) {
    if ((Select-String -Path $f.FullName -Pattern '状态.*草稿' -Quiet) -and
        ($f.LastWriteTime -lt (Get-Date).AddDays(-$StaleDays))) {
        Warn "decision/$($f.Directory.Name)/$($f.Name) 草稿悬挂超 $StaleDays 天 → 提醒用户核对，别让草稿烂在堆里"
    }
}

# 6. impl/：单文件行数健康线 + 文件总数（含 conventions.md）
$ImplDir = Join-Path $Memo "impl"
$implAll = @()
if (Test-Path $ImplDir -PathType Container) {
    $implAll = @(Get-ChildItem $ImplDir -File -Filter "*.md")
}
foreach ($f in $implAll) {
    $lines = (Get-Content $f.FullName -Encoding UTF8).Count
    if ($lines -gt $ImplHard) {
        Warn "impl/$($f.Name) $lines 行，超 $ImplHard 行强提示线 → 疑似超职责，拆分或说明理由（以职责为准，不以行数为准）"
    } elseif ($lines -gt $ImplWarn) {
        Warn "impl/$($f.Name) $lines 行，超 $ImplWarn 行提醒线 → 自查是否复述代码/混职责；单职责超线可接受并在文档内批注理由"
    }
}
if ($implAll.Count -gt $ImplFiles) {
    Warn "impl/ 共 $($implAll.Count) 个文件（>$ImplFiles）→ 在镜像代码结构的信号，退一步合并"
}

# 7. ARCHITECTURE.md：一页以内
$Arch = Join-Path $Memo "ARCHITECTURE.md"
if (Test-Path $Arch) {
    $archLineCount = (Get-Content $Arch -Encoding UTF8).Count
    if ($archLineCount -gt $ArchLines) {
        Warn "ARCHITECTURE.md $archLineCount 行，超一页（$ArchLines 行）→ 只留入口地图，超过就删"
    }
} else {
    Warn "ARCHITECTURE.md 缺失"
}

# 8. PROGRESS.md：进行中条数 / 待合并堆积
$Progress = Join-Path $Memo "PROGRESS.md"
if (Test-Path $Progress) {
    $doing = 0
    $sec = $false
    foreach ($line in (Get-Content $Progress -Encoding UTF8)) {
        if ($line -match '^## ') { $sec = ($line -match '进行中') }
        if ($sec -and $line -match '^- ') { $doing++ }
    }
    if ($doing -gt $ProgressDoing) {
        Warn "PROGRESS.md「进行中」共 $doing 条（>$ProgressDoing）→ 该收口或拆分"
    }
    $pending = @(Select-String -Path $Progress -Pattern '待合并').Count
    if ($pending -gt $PendingMerge) {
        Warn "PROGRESS.md「待合并」共 $pending 条（>$PendingMerge）→ 合并节奏可能已停，提醒用户处理"
    }
} else {
    Warn "PROGRESS.md 缺失"
}

# 9. 体检超期（.last-audit 由体检收尾时覆写）
$Audit = Join-Path $Memo ".last-audit"
if (-not (Test-Path $Audit)) {
    Warn ".memoZ/.last-audit 不存在 → 从未体检或记录丢失，建议做一次记忆体检"
} elseif (((Get-Item $Audit -Force).LastWriteTime) -lt (Get-Date).AddDays(-$StaleDays)) {
    Warn "距上次体检超 $StaleDays 天 → 建议做一次记忆体检"
}

# 10. 易碎行号："文件:行" 写进文档的瞬间就是负债（archive/ 不查；含 // 的是 URL 的 host:port，不算）
$mdFiles = @(Get-ChildItem $Memo -Recurse -File -Filter "*.md" | Where-Object { $_.FullName -notmatch 'archive' })
$fragile = @()
foreach ($hit in ($mdFiles | Select-String -Pattern '[A-Za-z0-9_./-]+\.[A-Za-z0-9]+:[0-9]+')) {
    foreach ($m in $hit.Matches) {
        if ($m.Value -notmatch '//' -and $m.Value -notmatch '([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]+') { $fragile += "$($hit.Path):$($hit.LineNumber): $($m.Value)" }
    }
}
$fragile = @($fragile | Select-Object -First 10)
if ($fragile.Count -gt 0) {
    Warn ("疑似「文件:行」行号（一改就过期，写接口名不写行号）:`n" + ($fragile -join "`n"))
}

if ($script:Findings -eq 0) {
    Write-Output "OK: .memoZ/ 机器校验通过"
    exit 0
}
Write-Output "---"
Write-Output "共 $script:Findings 项发现（均为健康线告警，按 SKILL.md 对应规则处理）"
exit 1
