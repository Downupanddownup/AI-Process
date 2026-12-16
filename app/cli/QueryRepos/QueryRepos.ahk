#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

; 命令行入口：仓库清单（只读）。给 AI 的第一层——有哪些仓库。
;
; 用法：QueryRepos.bat [--archived all|none|only] [--with-activity] [--out 路径]
; 产物：--out 指定的文件，缺省 %TEMP%\AIProcess-Repos\latest.md。
; 成败只认产物文件：成功是报告，失败是错误说明；退出码 0 成功 / 1 参数或运行错误。

global AppRoot := ""
global OutPath := ""

#Include %A_ScriptDir%\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\modules\core\DataFileUtils.ahk
#Include %A_ScriptDir%\..\..\modules\core\Logger.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DomainConventions.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeStatsReader.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\TopLevelThemeActivity.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeTree.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\RepositoryThemeIndex.ahk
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
        rows := BuildRepoRows(opts["archived"])
        report := RenderReport(rows, opts["archived"])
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
    opts := Map("archived", "all", "out", "", "help", false)

    index := 1
    while (index <= args.Length) {
        name := args[index]
        switch name {
            case "--with-activity":
                index += 1
                continue ; 兼容旧参数，始终显示活动
            case "--archived":
                index++
                if (index > args.Length || !RegExMatch(args[index], "^(all|none|only)$"))
                    throw Error("--archived 需要 all、none 或 only")
                opts["archived"] := args[index]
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

BuildRepoRows(scope) {
    global Repositories
    rows := []
    for repo in Repositories {
        root := repo["path"]
        row := {name: repo["name"], path: root, created: "—", stamp: "", problem: ""}
        try {
            indexData := RepositoryThemeIndex.Build(root, &counts)
            row.counts := counts
            row.full := indexData["summary"]
            row.selfOnlyPaths := RepositoryThemeIndex.SelfOnlyPaths(indexData["themes"])
            row.range := scope = "all" ? row.full : RepositoryThemeIndex.Summarize(indexData["themes"], scope)
            if row.range["knownActivityCount"]
                row.stamp := row.range["lastActiveAt"]
            try row.created := FormatTime(FileGetTime(root, "C"), "yyyy-MM-dd HH:mm")
        } catch as e {
            row.problem := DirExist(root) ? e.Message : "路径不存在或不可读"
        }
        pos := 1
        while (pos <= rows.Length) {
            other := rows[pos]
            cmp := StrCompare(row.stamp, other.stamp)
            if (cmp > 0 || (cmp = 0 && StrCompare(root, other.path) < 0))
                break
            pos++
        }
        rows.InsertAt(pos, row)
    }
    return rows
}

RenderReport(rows, scope) {
    lines := ["# 仓库清单 · 快照 " FormatTime(, "yyyy-MM-dd HH:mm"), ""]
    rangeName := Map("all", "全仓（含已归档主题）", "none", "未归档主题", "only", "已归档主题")[scope]
    lines.Push("活动比较范围为" rangeName "。例如 2/3 表示范围内 3 个顶级主题中有 2 个提供了活动时间，另 1 个未参与比较。")
    lines.Push("")
    lines.Push("最近活动取自主题日志，包含已汇总的子主题活动。时间并列时列出全部对应主题。清单生成时间见标题。目录数和归档分布始终按全仓统计。")
    lines.Push("")
    lines.Push("| 名称 | 路径 | 创建时间 | 未归档目录 | 已归档目录 | 顶级总数 | 未归档主题 | 已归档主题 | 有活动时间的主题数 / 顶级主题数 | 最近一次有记录的主题活动 | 对应顶级主题（归档状态及相对路径） |")
    lines.Push("|---|---|---|---|---|---|---|---|---|---|---|")
    missing := 0
    for row in rows {
        line := "| " row.name " | " row.path " | " row.created " | "
        if (row.problem != "") {
            missing++
            lines.Push(line "— | — | — | — | — | — | — | " row.problem " |")
            continue
        }
        full := row.full, view := row.range
        line .= row.counts[1] " | " row.counts[2] " | " full["totalCount"] " | " full["unarchivedCount"] " | " full["archivedCount"] " | "
        line .= view["knownActivityCount"] "/" view["totalCount"]
        if view["selfOnlyCount"]
            line .= "<br>其中 " view["selfOnlyCount"] " 个主题只能查到自身记录，可能遗漏子主题里更晚的活动。"
        line .= " | " RepositoryThemeIndex.ActivityLabel(view) " | "
        for i, rel in view["latestTopLevelThemes"] {
            SplitPath(rel, &name, &parent)
            line .= (i > 1 ? "<br>" : "") (parent = "" ? rel "（未归档）" : name "（已归档）" rel)
            if row.selfOnlyPaths.Has(rel)
                line .= "（只查到该主题自身的时间，子主题活动未知）"
        }
        lines.Push(line (view["knownActivityCount"] ? "" : "—") " |")
    }
    lines.Push("")
    lines.Push("合计：" rows.Length " 个仓库；不可用 " missing)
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
    text .= "  QueryRepos.bat --with-activity   兼容旧参数，默认按最近活动降序`n"
    text .= "  QueryRepos.bat --out x.md        指定产物路径`n`n"
    text .= "--archived all|none|only 筛选活动范围；列出主题数、有活动时间的主题数和最近顶级主题。`n"
    text .= "名称取目录名；目录数只数一级目录，排除归档容器与保留目录。`n"
    text .= "产物缺省 %TEMP%\AIProcess-Repos\latest.md；成败只认产物文件。`n"
    text .= "退出码：0 成功（含 --help）/ 1 参数或运行错误。"
    return text
}
