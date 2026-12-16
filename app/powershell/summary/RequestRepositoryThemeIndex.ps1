param([Parameter(Mandatory = $true)][string]$ThemePath)
$ErrorActionPreference = 'Stop'
$app = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
try {
    $script = Join-Path $app 'cli\RefreshRepositoryThemeIndex\RefreshRepositoryThemeIndex.ahk'
    if (!(Test-Path -LiteralPath $script)) { throw "缺少入口 $script" }
    $candidates = @((Get-Command AutoHotkey.exe -ErrorAction SilentlyContinue).Source)
    foreach ($key in 'HKLM:\SOFTWARE\AutoHotkey','HKCU:\SOFTWARE\AutoHotkey') {
        $dir = (Get-ItemProperty $key -ErrorAction SilentlyContinue).InstallDir
        if ($dir) { $candidates += Join-Path $dir 'v2\AutoHotkey.exe' }
    }
    $candidates += "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey.exe","$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey.exe"
    $exe = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) -and (Get-Item -LiteralPath $_).VersionInfo.FileMajorPart -eq 2 } | Select-Object -First 1
    if (!$exe) { throw '没有可用的 AutoHotkey v2' }
    Start-Process -FilePath $exe -ArgumentList "/ErrorStdOut `"$script`" --top-level-theme `"$ThemePath`"" -WindowStyle Hidden
} catch {
    $logs = Join-Path $app 'logs'
    [void][IO.Directory]::CreateDirectory($logs)
    Add-Content -LiteralPath (Join-Path $logs 'RepositoryIndexRefresh.log') -Encoding UTF8 -Value "$(Get-Date -Format s) 启动失败 $ThemePath $_"
}
