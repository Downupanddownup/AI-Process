# 独立临时项目，保留产物供复查。窗口会话用桩，业务及命令入口用项目副本。
param([string]$Ahk="$env:ProgramFiles\AutoHotkey\v2\AutoHotkey.exe")
$ErrorActionPreference='Stop'
$work=Join-Path $env:TEMP ("仓库测试 "+[guid]::NewGuid().ToString('N'))
Write-Host $work
$app="$work\app"
$repo="$work\项目 A\需求"
$meta="$repo\.aiprocess-repo"
$index="$meta\主题索引.json"
$view="$meta\仓库概览.md"
$refresh="$app\cli\RefreshRepositoryThemeIndex\RefreshRepositoryThemeIndex.ahk"
function Put-Text($path,$text) {
    [void][IO.Directory]::CreateDirectory((Split-Path $path))
    if ($path.EndsWith(".jsonl")) { $text += "`n" }
    [IO.File]::WriteAllText($path,$text,[Text.UTF8Encoding]::new($false))
}
function Assert-Result($ok,$msg) { if (!$ok) { throw $msg } }
function Invoke-TestEntry($script,$arguments,[int]$expected=0) {
    $p=Start-Process -FilePath $Ahk -ArgumentList "/ErrorStdOut `"$script`" $arguments" -WindowStyle Hidden -PassThru
    Assert-Result ($p.WaitForExit(15000) -and $p.ExitCode -eq $expected) "$script $arguments 退出码 $($p.ExitCode)"
}
function Read-Index { [IO.File]::ReadAllText($index) | ConvertFrom-Json }
function Read-Overview {
    $raw=[IO.File]::ReadAllText($view)
    $body=($raw -split '<!--')[0]
    $id=(Read-Index).contentId
    Assert-Result ($raw -match "(?s)<!-- 同步校验：.*contentId: $id\s*-->\s*$" -and $body -notmatch '[a-f0-9]{64}|时间覆盖|仅自身') '校验值及术语展示异常'
    return $body
}
function Wait-Index($check) {
    for ($i=0;$i -lt 100;$i++) {
        if ((Test-Path $index) -and (& $check)) { return }
        Start-Sleep -Milliseconds 60
    }
    throw "后台发布超时 $check"
}
function Measure-Tree($dir) {
    (Get-ChildItem -LiteralPath $dir -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        $_.FullName.Substring($dir.Length) + (Get-FileHash -LiteralPath $_.FullName).Hash + $_.LastWriteTimeUtc.Ticks
    }) -join ';'
}
foreach ($dir in 'lib','cli','modules\core','modules\business','powershell') {
    [void][IO.Directory]::CreateDirectory((Split-Path "$app\$dir"))
    Copy-Item -LiteralPath "$PSScriptRoot\..\app\$dir" -Destination "$app\$dir" -Recurse
}
Put-Text "$work\history\repositories.json" (@{path=$repo}|ConvertTo-Json -Compress)
Put-Text "$work\history\index\2026-12-16.jsonl" (@{path="$repo\A";time="2026-12-16 10:00:00";theme='A'}|ConvertTo-Json -Compress)
foreach ($name in 'A','B','归档\A','A\实施步骤\01') { Put-Text "$repo\$name\需求.txt" 'sample' }
Put-Text "$repo\资料\a.txt" 'skip'
$a="$repo\A\.aiprocess\stats.json"
$b="$repo\B\.aiprocess\stats.json"
$c="$repo\归档\A\.aiprocess\stats.json"
$recent='{"aggregate":{"lastActiveAt":"2026-12-15 13:14:15"}}'
$older='{"aggregate":{"lastActiveAt":"2026-12-14 11:11:11"}}'
Put-Text $a $recent
Put-Text $c $older
$arg="--repo `"$repo`""
Invoke-TestEntry $refresh $arg
$s=(Read-Index).summary
Assert-Result ((Read-Index).themes[1].activitySource -eq 'missing') '缺统计来源'
Assert-Result ($s.totalCount -eq 3 -and $s.archivedCount -eq 1 -and $s.knownActivityCount -eq 2 -and $s.latestTopLevelThemes[0] -eq 'A') '全仓范围错误'
Assert-Result ((Read-Overview).Contains('其余 1 个缺少时间，未参与比较') -and (Read-Overview).Contains('最近一次有记录的主题活动') -and (Read-Overview).Contains('“总跨度”的结束时间') -and (Read-Overview).Contains('“计算时间”表示统计生成时间')) '缺统计时须解释比较范围'
$before=Measure-Tree $repo
1..10 | ForEach-Object { Invoke-TestEntry $refresh $arg }
foreach ($scope in 'all','only','none') {
    Invoke-TestEntry "$app\cli\QueryRepos\QueryRepos.ahk" "--with-activity --archived $scope --out `"$work\$scope.md`""
    $coverage=@{all='2/3';only='1/1';none='1/2'}[$scope]
    $report=[IO.File]::ReadAllText("$work\$scope.md")
    Assert-Result ($report.Contains($coverage) -and $report.Contains('有活动时间的主题数 / 顶级主题数') -and $report -notmatch '仅自身|只能查到自身记录') "范围 $scope"
}
Invoke-TestEntry "$app\cli\QueryThemes\QueryThemes.ahk" "$arg --out `"$work\cards`""
Assert-Result ((Measure-Tree $repo) -eq $before) '重复发布或只读查询改变文件'
Put-Text $c $recent
Put-Text $b '{"time":{"lastActiveAt":"2024-01-01 00:00:00"}}'
Invoke-TestEntry $refresh $arg
$s=(Read-Index).summary
Assert-Result ($s.latestTopLevelThemes.Count -eq 2 -and $s.selfOnlyCount -eq 1) '并列或回退'
Assert-Result ((Read-Overview).Contains('并列最晚') -and (Read-Overview).Contains('1 个只能查到顶级主题自身的时间')) '并列和仅自身时间未解释'
Put-Text $b '{"time":{"lastActiveAt":"2026-12-15 13:14:15"}}'
Invoke-TestEntry $refresh $arg
Invoke-TestEntry "$app\cli\QueryRepos\QueryRepos.ahk" "--out `"$work\self.md`""
$report=[IO.File]::ReadAllText("$work\self.md")
Assert-Result ($report.Contains('其中 1 个主题只能查到自身记录') -and $report.Contains('B（未归档）（只查到该主题自身的时间') -and $report -notmatch '仅自身') '并列时应指出哪条时间缺少汇总'
Assert-Result ((Read-Overview) -match '\[B\].*\r?\n  - 只查到该主题自身的时间' -and (Read-Overview) -match '\[A\].*含已汇总的子主题活动') '概览按主题解释来源'
Put-Text $b '{"aggregate":{"lastActiveAt":"2025-02-30 00:00:00"}}'
Put-Text $c $older
$lock=[IO.File]::Open($view,'Open','Read','None')
try { Invoke-TestEntry $refresh $arg 1 } finally { $lock.Dispose() }
Invoke-TestEntry $refresh $arg
Assert-Result ((Read-Index).summary.knownActivityCount -eq 2 -and [IO.File]::ReadAllText($view).Contains((Read-Index).contentId)) '部分发布恢复'
$jobs=foreach ($i in 1..3) {
    if ($i -eq 2) { Put-Text $c $recent }
    Start-Process -FilePath $Ahk -ArgumentList "/ErrorStdOut `"$refresh`" $arg" -WindowStyle Hidden -PassThru
}
foreach ($p in $jobs) { Assert-Result ($p.WaitForExit(10000) -and $p.ExitCode -eq 0) '并发发布' }
Assert-Result ((Read-Index).summary.latestTopLevelThemes.Count -eq 2) '并发末态'
Write-Host 'PASS 范围、只读、重复、并列、日期、并发、部分发布恢复'
Put-Text "$app\archive-test.ahk" @'
#Requires AutoHotkey v2.0
#Warn All, Off
#Include lib\JSON.ahk
#Include modules\core\DataFileUtils.ahk
#Include modules\core\Logger.ahk
#Include modules\business\services\DomainConventions.ahk
#Include modules\business\services\RepositoryIndexRefresh.ahk
#Include modules\business\RepositoryManager.ahk
#Include modules\business\HistoryIndexManager.ahk
#Include modules\business\ArchiveManager.ahk
global AppRoot := A_ScriptDir
GetSession(a,b) => ""
GetActiveWindowId() => 1
root := A_Args[1]
dirs := GetSelectableRepoDirectories(root)
if (dirs.Length != 3)
    ExitApp(2)
result := ArchiveThemes(root, ["A", "missing"])
ExitApp(result.success = 1 && result.failed = 1 && result.errors.Length = 1 ? 0 : 3)
'@
$before=Measure-Tree "$repo\A"
Invoke-TestEntry "$app\archive-test.ahk" "`"$repo`""
Wait-Index { (Read-Index).summary.archivedCount -eq 2 }
$new="$repo\归档\A_2"
Assert-Result ((Read-Index).summary.totalCount -eq 3 -and (Read-Index).summary.latestTopLevelThemes -contains '归档\A_2') '归档主题数或路径错误'
Assert-Result ((Measure-Tree $new) -eq $before) '归档改写内容'
Assert-Result (([IO.File]::ReadAllText("$work\history\index\2026-12-16.jsonl")|ConvertFrom-Json).path -eq $new) '归档历史'
Invoke-TestEntry "$app\cli\CostQuery\QueryThemeCost.ahk" "--theme `"$new`" --out `"$work\cost.md`""
Invoke-TestEntry "$app\cli\ThemeManifest\ThemeManifest.ahk" "--theme `"$new`" --out `"$work\manifest`""
Write-Host 'PASS 归档、重名、原文与成本入口'
$step="$new\实施步骤\01"
Put-Text "$step\.aiprocess\log.jsonl" '{"time":"2026-12-16 12:34:56","action":"建需求"}'
Put-Text "$new\.aiprocess\log.jsonl" '{"time":"2026-12-10 12:34:56","action":"建需求"}'
[void][IO.Directory]::CreateDirectory("$app\config")
[IO.File]::WriteAllText("$app\config\settings.ini","[Window1]`r`nCurrentDir=$step`r`nAgentName=Test`r`n",[Text.Encoding]::Unicode)
$timer=[Diagnostics.Stopwatch]::StartNew()
& powershell -ExecutionPolicy Bypass -File "$app\powershell\notification\ShowCenterNotification.ps1" -WindowId 1 -Silent
$notification=$timer.ElapsedMilliseconds
Wait-Index { (Read-Index).summary.latestTopLevelThemes[0] -eq '归档\A_2' -and (Read-Index).summary.latestTopLevelThemes.Count -eq 1 }
Assert-Result ((Read-Index).summary.lastActiveAt -eq ([IO.File]::ReadAllText("$new\.aiprocess\stats.json")|ConvertFrom-Json).aggregate.lastActiveAt) '子主题级联时间'
Write-Host "PASS 静默完成与级联 $notification ms，含后台发布 $($timer.ElapsedMilliseconds) ms"
$other="$work\冲突\need"
Put-Text "$other\.aiprocess-repo\需求.txt" '保留'
Invoke-TestEntry $refresh "--repo `"$other`"" 1
Assert-Result (!(Test-Path "$other\.aiprocess-repo\主题索引.json")) '冲突覆盖'
Invoke-TestEntry $refresh "--top-level-theme `"$step`"" 1
Write-Host 'PASS 冲突和非顶级拒写'

# 空仓、首次创建和重复打开。直接加载实际 UpgradeToDomain，只替代流程归属写入。
$empty="$work\新项目\need"
[void][IO.Directory]::CreateDirectory("$empty\新主题")
Invoke-TestEntry $refresh "--repo `"$empty`""
$emptyIndex="$empty\.aiprocess-repo\主题索引.json"
$emptyView="$empty\.aiprocess-repo\仓库概览.md"
Assert-Result ([IO.File]::ReadAllText($emptyView).Contains('暂无可比较的主题')) '空仓说明'
Assert-Result (([IO.File]::ReadAllText($emptyIndex)|ConvertFrom-Json).summary.totalCount -eq 0) '空仓库'
Put-Text "$app\creation-test.ahk" @'
#Requires AutoHotkey v2.0
#Warn All, Off
#Include modules\core\DataFileUtils.ahk
#Include modules\core\Logger.ahk
#Include modules\business\services\DomainConventions.ahk
#Include modules\business\services\ThemeTree.ahk
#Include modules\business\services\RepositoryIndexRefresh.ahk
#Include modules\business\ThemeManager.ahk
global AppRoot := A_ScriptDir
class FlowResolver {
    static EnsureInherited(dir, reason) => true
}
first := UpgradeToDomain(A_Args[1])
second := UpgradeToDomain(A_Args[1])
ExitApp(!first && second ? 0 : 1)
'@
Invoke-TestEntry "$app\creation-test.ahk" "`"$empty\新主题`""
Wait-Index { ([IO.File]::ReadAllText($emptyIndex)|ConvertFrom-Json).summary.totalCount -eq 1 }
Start-Sleep -Milliseconds 250
$s=([IO.File]::ReadAllText($emptyIndex)|ConvertFrom-Json).summary
Assert-Result ($s.knownActivityCount -eq 0 -and !$s.latestTopLevelThemes.Count) '无时间不得指定最近主题'
$log="$app\logs\AIProcess_$(Get-Date -Format yyyy-MM-dd).log"
Assert-Result ([IO.File]::ReadAllText($emptyView).Contains('暂时无法判断')) '时间未知说明'
$publishedBefore=@(Select-String -LiteralPath $log -SimpleMatch "仓库主题索引 $empty ").Count
Assert-Result ($publishedBefore -eq 2) '重复打开触发刷新'
Put-Text "$empty\新主题\.aiprocess\log.jsonl" '{"time":"2026-12-16 13:00:00","action":"建需求"}'
[void][IO.Directory]::CreateDirectory("$empty\新主题\.aiprocess\统计.md")
& powershell -NoProfile -ExecutionPolicy Bypass -File "$app\powershell\summary\ComputeThemeStats.ps1" -ThemePath "$empty\新主题" -RefreshRepositoryIndex
Start-Sleep -Milliseconds 500
Assert-Result (([IO.File]::ReadAllText($emptyIndex)|ConvertFrom-Json).summary.knownActivityCount -eq 0) '统计失败误发布'
Write-Host 'PASS 空仓、新建、重复打开与统计故障隔离（预期上方出现写入失败警告）'
