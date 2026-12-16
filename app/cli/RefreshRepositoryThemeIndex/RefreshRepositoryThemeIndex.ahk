#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
#Include %A_ScriptDir%\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\modules\core\DataFileUtils.ahk
#Include %A_ScriptDir%\..\..\modules\core\Utf8Digest.ahk
#Include %A_ScriptDir%\..\..\modules\core\Logger.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DomainConventions.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeStatsReader.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\TopLevelThemeActivity.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeTree.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\RepositoryThemeIndex.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\RepositoryThemeIndexPublisher.ahk

global AppRoot := A_ScriptDir "\..\.."
try {
    if (A_Args.Length != 2 || !RegExMatch(A_Args[2], "i)^(?:[a-z]:\\|\\\\)") || InStr(A_Args[2], "*") || InStr(A_Args[2], "?"))
        throw Error("需要 --repo 或 --top-level-theme 及绝对路径")
    target := NormalizePath(A_Args[2])
    if !DirExist(target)
        throw Error("目录不存在")
    Loop Files, target, "D"
        target := A_LoopFileFullPath
    switch A_Args[1] {
        case "--repo": root := target
        case "--top-level-theme": root := ThemeTree.RepositoryOfTopLevel(target)
        default: throw Error("未知参数")
    }
    if !DomainConventions.IsRepoRootDir(root)
        throw Error("不符合仓库或顶级主题约定")
    status := RepositoryThemeIndexPublisher.Refresh(root)
    LogInfo("仓库主题索引 " root " " status)
    try FileAppend(status "`n", "*", "UTF-8")
    ExitApp(0)
} catch as e {
    reason := "仓库主题索引 " (A_Args.Length >= 2 ? A_Args[2] : "") " 失败 " e.Message " " e.Extra " @" e.Line
    LogError(reason)
    try FileAppend(reason "`n", "**", "UTF-8")
    ExitApp(1)
}
