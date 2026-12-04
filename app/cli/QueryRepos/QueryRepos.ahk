#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

; 命令行入口：仓库清单（只读）。给 AI 的第一层——有哪些仓库。
;
; 用法：QueryRepos.bat [--with-activity] [--out 路径]
; 产物：--out 指定的文件，缺省 %TEMP%\AIProcess-Repos\latest.md。
; 成败只认产物文件：成功是报告，失败是错误说明；退出码 0 成功 / 1 参数或运行错误。

global AppRoot := ""
global OutPath := ""

#Include %A_ScriptDir%\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\modules\core\DataFileUtils.ahk
#Include %A_ScriptDir%\..\..\modules\core\Logger.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DomainConventions.ahk
#Include %A_ScriptDir%\..\..\modules\business\RepositoryManager.ahk

OnError(OnQueryError)
SetTimer(OnQueryTimeout, -180000)

Main()


; ==================== 入口 ====================

Main() {
    global AppRoot, OutPath

    OutPath := ResolveOutPath("")

    AppRoot := ResolveAppRoot()
    if (AppRoot = "") {
        Fail("找不到项目根：脚本所在目录向上没有 modules 目录", 1)
    }

    try {
        opts := ParseArgs(A_Args)
    } catch as e {
        Fail("参数错误：" e.Message, 1, true)
    }

    OutPath := ResolveOutPath(opts["out"])
    if (DirExist(OutPath)) {
        badPath := OutPath
        OutPath := A_Temp "\AIProcess-Repos-latest.md"
        Fail("产物路径是个目录：" badPath, 1)
    }

    if (opts["help"]) {
        WriteReport(UsageText())
        ExitApp(0)
    }

    try {
        InitRepositoryManager()
        rows := BuildRepoRows(opts["withActivity"])
        report := RenderReport(rows, opts["withActivity"])
    } catch as e {
        Fail("运行异常（第 " e.Line " 行）：" e.Message, 1)
    }

    WriteReport(report)
    ExitApp(0)
}


OnQueryError(err, mode) {
    try {
        Fail("运行异常（第 " err.Line " 行）：" err.Message, 1)
    } catch {
        ExitApp(1)
    }
}


OnQueryTimeout(*) {
    try {
        Fail("查询超时（180 秒）", 1)
    } catch {
        ExitApp(1)
    }
}


; ==================== 参数 ====================

ParseArgs(args) {
    opts := Map("withActivity", false, "out", "", "help", false)

    index := 1
    while (index <= args.Length) {
        name := args[index]
        switch name {
            case "--with-activity":
                opts["withActivity"] := true
            case "--help", "-h":
                opts["help"] := true
            case "--out":
                if (index = args.Length) {
                    throw Error("--out 后面缺少值")
                }
                index += 1
                opts["out"] := Trim(args[index])
            default:
                throw Error("不认识的参数：" name)
        }
        index += 1
    }

    return opts
}


; ==================== 取数 ====================

BuildRepoRows(withActivity) {
    global Repositories

    rows := []
    for repo in Repositories {
        path := repo["path"]
        exists := DirExist(path)

        created := ""
        if (exists) {
            try created := FileGetTime(path, "C")
        }

        active := 0
        archived := 0
        if (exists) {
            counts := CountTopDirs(path)
            active := counts["active"]
            archived := counts["archived"]
        }

        lastActive := ""
        if (withActivity && exists) {
            lastActive := ReadLastActive(path)
        }

        rows.Push(Map(
            "name", repo["name"],
            "path", path,
            "exists", exists,
            "created", created,
            "active", active,
            "archived", archived,
            "lastActive", lastActive
        ))
    }

    if (withActivity) {
        rows := SortByActivity(rows)
    }

    return rows
}


; 一级目录计数：未归档排除 归档 与 .aiprocess；已归档只数 归档\ 下的一级目录。
CountTopDirs(repoPath) {
    active := 0
    for name in ListDirNames(repoPath) {
        if (name = "归档" || name = ".aiprocess") {
            continue
        }
        active += 1
    }

    archived := 0
    archiveDir := repoPath "\归档"
    if (DirExist(archiveDir)) {
        for name in ListDirNames(archiveDir) {
            archived += 1
        }
    }

    return Map("active", active, "archived", archived)
}


ListDirNames(dirPath) {
    names := []
    Loop Files, dirPath "\*", "D" {
        names.Push(A_LoopFileName)
    }
    return names
}


; 最近活动：一级主题的 stats.json 里 aggregate.lastActiveAt 的最大值。
; 不递归——根统计单元的 aggregate 已含子主题。
ReadLastActive(repoPath) {
    latest := ""

    for name in ListDirNames(repoPath) {
        if (name = "归档" || name = ".aiprocess") {
            continue
        }

        statsFile := repoPath "\" name "\.aiprocess\stats.json"
        if (!FileExist(statsFile)) {
            continue
        }

        try {
            data := JSON.Load(FileRead(statsFile, "UTF-8"))
        } catch {
            continue
        }

        if (!IsObject(data) || !data.Has("aggregate") || !IsObject(data["aggregate"])) {
            continue
        }

        aggregate := data["aggregate"]
        if (!aggregate.Has("lastActiveAt")) {
            continue
        }

        last := aggregate["lastActiveAt"]
        if (last = "") {
            continue
        }
        if (latest = "" || StrCompare(last, latest, true) > 0) {
            latest := last
        }
    }

    return latest
}


; 按最近活动降序；空值排尾。日期是定长字符串，可直接比较。
SortByActivity(rows) {
    sorted := []
    without := []

    for row in rows {
        if (row["lastActive"] = "") {
            without.Push(row)
            continue
        }

        index := 1
        while (index <= sorted.Length && StrCompare(sorted[index]["lastActive"], row["lastActive"], true) >= 0) {
            index++
        }
        sorted.InsertAt(index, row)
    }

    for row in without {
        sorted.Push(row)
    }

    return sorted
}


; ==================== 渲染 ====================

RenderReport(rows, withActivity) {
    missing := 0
    for row in rows {
        if (!row["exists"]) {
            missing += 1
        }
    }

    lines := []
    lines.Push("# 仓库清单 · 快照 " FormatTime(, "yyyy-MM-dd HH:mm"))
    lines.Push("")
    lines.Push("口径：名称取目录名；目录数只数一级目录，排除 `归档` 与 `.aiprocess`；路径不存在时字段记 `—`。")
    lines.Push("")

    if (rows.Length = 0) {
        lines.Push("没有登记的仓库。")
        return JoinLines(lines)
    }

    header := "| 名称 | 路径 | 创建时间 | 未归档目录 | 已归档目录 |"
    separator := "|---|---|---|---|---|"
    if (withActivity) {
        header .= " 最近活动 |"
        separator .= "---|"
    }
    lines.Push(header)
    lines.Push(separator)

    for row in rows {
        name := row["name"]
        if (!row["exists"]) {
            name .= "（路径不存在）"
        }

        created := (row["created"] = "") ? "—" : FormatTime(row["created"], "yyyy-MM-dd HH:mm")
        active := row["exists"] ? String(row["active"]) : "—"
        archived := row["exists"] ? String(row["archived"]) : "—"

        line := "| " name " | " row["path"] " | " created " | " active " | " archived " |"
        if (withActivity) {
            last := (row["lastActive"] = "") ? "—" : row["lastActive"]
            line .= " " last " |"
        }
        lines.Push(line)
    }

    lines.Push("")
    summary := "合计：" rows.Length " 个仓库"
    if (missing > 0) {
        summary .= " · 路径缺失 " missing
    }
    lines.Push(summary)

    return JoinLines(lines)
}


JoinLines(lines) {
    text := ""
    for index, line in lines {
        if (index > 1) {
            text .= "`n"
        }
        text .= line
    }
    return text "`n"
}


; ==================== 产物 ====================

; 脚本在 app/cli/QueryRepos/ 下，向上找含 modules 的目录即 app 根
ResolveAppRoot() {
    dir := A_ScriptDir
    Loop 8 {
        if (DirExist(dir "\modules")) {
            return dir
        }
        parent := RegExReplace(dir, "\\[^\\]+$")
        if (parent = "" || parent = dir) {
            break
        }
        dir := parent
    }
    return ""
}


; 产物路径：空 → 临时目录固定名；相对 → 临时目录下（不跟当前目录走）；绝对 → 原样。
ResolveOutPath(raw) {
    name := Trim(raw)
    if (name = "") {
        return A_Temp "\AIProcess-Repos\latest.md"
    }
    if (RegExMatch(name, "^[A-Za-z]:[\\/]") || SubStr(name, 1, 2) = "\\") {
        return name
    }
    return A_Temp "\AIProcess-Repos\" name
}


; 路径是否落在项目根内（AppRoot 的上一级）。落在里面不拦，只提示。
IsUnderProject(path) {
    global AppRoot

    projectRoot := RegExReplace(AppRoot, "\\[^\\]+$")
    if (projectRoot = "" || projectRoot = AppRoot) {
        return false
    }
    prefix := StrLower(NormalizePath(projectRoot)) "\"
    return InStr(StrLower(NormalizePath(path)), prefix) = 1
}


WriteReport(text) {
    global OutPath

    if (IsUnderProject(OutPath)) {
        text := "> 产物写在项目内：" OutPath "`n`n" text
    }

    dir := RegExReplace(OutPath, "\\[^\\]+$")
    if (dir != "" && dir != OutPath && !DirExist(dir)) {
        try DirCreate(dir)
    }

    try {
        FileDelete(OutPath)
    }

    try {
        FileAppend(text, OutPath, "UTF-8")
    } catch {
        OutPath := A_Temp "\AIProcess-Repos-latest.md"
        text := "> 实际写入：" OutPath "（原目标不可写）`n`n" text
        try {
            FileAppend(text, OutPath, "UTF-8")
        }
    }

    try {
        FileAppend("已写入：" OutPath "`n", "*")
    }
}


Fail(message, code, withUsage := false) {
    text := "错误：" message "`n"
    if (withUsage) {
        text .= "`n" UsageText()
    }
    WriteReport(text)
    ExitApp(code)
}


UsageText() {
    text := "# 仓库清单（QueryRepos）· 用法`n`n"
    text .= "  QueryRepos.bat                   列出全部仓库`n"
    text .= "  QueryRepos.bat --with-activity   加最近活动列，并按它降序`n"
    text .= "  QueryRepos.bat --out x.md        指定产物路径`n`n"
    text .= "列：名称 / 路径 / 创建时间 / 未归档目录 / 已归档目录（+ 最近活动）。`n"
    text .= "名称取目录名；目录数只数一级目录，排除 归档 与 .aiprocess。`n"
    text .= "产物缺省 %TEMP%\AIProcess-Repos\latest.md；成败只认产物文件。`n"
    text .= "退出码：0 成功（含 --help）/ 1 参数或运行错误。"
    return text
}
