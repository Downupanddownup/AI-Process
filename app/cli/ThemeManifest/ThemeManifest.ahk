#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

; 命令行入口：主题清单（只读）。给 AI 一张"谁接着谁"的文件关系清单。
;
; 用法：ThemeManifest.bat --theme <主题路径> [--out 目录]
; 产物：<out>\manifest.md，缺省 %TEMP%\AIProcess-Manifest\manifest.md。
; 成败只认产物文件；退出码 0 成功 / 1 参数或运行错误。

global OutDir := ""

#Include %A_ScriptDir%\..\..\modules\core\DataFileUtils.ahk
#Include %A_ScriptDir%\..\..\modules\core\Logger.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DomainConventions.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeTree.ahk

OnError(OnQueryError)
SetTimer(OnQueryTimeout, -120000)

Main()


; ==================== 入口 ====================

Main() {
    global OutDir

    OutDir := ResolveOutDir("")

    try {
        opts := ParseArgs(A_Args)
    } catch as e {
        Fail("参数错误：" e.Message, 1, true)
    }

    if (opts["help"] || opts["theme"] = "") {
        WriteManifest(UsageText())
        ExitApp(0)
    }

    OutDir := ResolveOutDir(opts["out"])

    themePath := NormalizePath(opts["theme"])
    if (!DirExist(themePath)) {
        Fail("主题目录不存在：" themePath, 1)
    }

    try {
        node := ThemeTree.ScanNode(themePath)
        tree := CountTree(themePath)
        lines := RenderManifest(node, tree)
    } catch as e {
        Fail("运行异常（第 " e.Line " 行）：" e.Message, 1)
    }

    WriteManifest(lines)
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
        Fail("查询超时（120 秒）", 1)
    } catch {
        ExitApp(1)
    }
}


; ==================== 参数 ====================

ParseArgs(args) {
    opts := Map("theme", "", "out", "", "help", false)

    index := 1
    while (index <= args.Length) {
        name := args[index]
        switch name {
            case "--help", "-h":
                opts["help"] := true
            case "--theme", "--out":
                if (index = args.Length) {
                    throw Error(name " 后面缺少值")
                }
                index += 1
                opts[SubStr(name, 3)] := Trim(args[index])
            default:
                throw Error("不认识的参数：" name)
        }
        index += 1
    }

    return opts
}


; ==================== 枚举 ====================

ListFileEntries(dirPath) {
    entries := []
    Loop Files, dirPath "\*", "F" {
        entries.Push(Map("name", A_LoopFileName, "size", A_LoopFileSize))
    }
    return entries
}


; 全树文件数与文本量：递归、排除 .aiprocess。
CountTree(root) {
    count := 0
    bytes := 0

    Loop Files, root "\*", "FR" {
        if (InStr(A_LoopFileFullPath, "\" DomainConventions.DataDir "\")) {
            continue
        }
        count += 1
        bytes += A_LoopFileSize
    }

    return Map("count", count, "bytes", bytes)
}


; ==================== 渲染 ====================

RenderManifest(rootNode, tree) {
    rows := []
    CollectRows(rootNode, 0, rows)

    maxWidth := 0
    for row in rows {
        label := row["indent"] row["label"] "/"
        maxWidth := Max(maxWidth, DisplayWidth(label))
    }

    lines := []
    lines.Push("# " rootNode["name"] " · 全树 " tree["count"] " 份（文本 " FormatByteSize(tree["bytes"]) "）")

    for row in rows {
        head := row["indent"] row["label"] "/"
        pad := maxWidth - DisplayWidth(head) + 2
        lines.Push(head Repeat(" ", pad) row["items"])
    }

    return lines
}


CollectRows(node, depth, rows) {
    label := (depth = 0) ? "根" : node["name"]
    rows.Push(Map(
        "indent", Repeat("  ", depth),
        "label", label,
        "items", BuildItems(node)
    ))

    for child in node["children"] {
        CollectRows(child, depth + 1, rows)
    }
}


BuildItems(node) {
    entries := ListFileEntries(node["path"])
    sizes := Map()
    for entry in entries {
        sizes[entry["name"]] := entry["size"]
    }

    briefName := node["name"] ".md"
    hasBrief := sizes.Has(briefName)
    hasReq := sizes.Has(DomainConventions.RequirementFile)
    hasImpl := sizes.Has(DomainConventions.ImplDocFile)
    hasDone := sizes.Has(DomainConventions.ExecutedFile)

    vMin := 0
    vMax := 0
    vCount := 0
    rCount := 0
    nonStandard := []

    for entry in entries {
        name := entry["name"]

        if (RegExMatch(name, "^v(\d+)\.md$", &m)) {
            index := Integer(m[1])
            vCount += 1
            if (vMin = 0 || index < vMin) {
                vMin := index
            }
            if (index > vMax) {
                vMax := index
            }
            continue
        }
        if (RegExMatch(name, "^对v\d+的回复\.txt$")) {
            rCount += 1
            continue
        }
        if (name = briefName
            || name = DomainConventions.RequirementFile
            || name = DomainConventions.ImplDocFile
            || name = DomainConventions.ExecutedFile) {
            continue
        }

        nonStandard.Push(name)
    }

    ; 头部：说明 · 需求
    head := ""
    if (hasBrief) {
        head .= briefName "（说明）"
    }
    if (hasReq) {
        head .= (head = "" ? "" : " · ") DomainConventions.RequirementFile " " FormatByteSize(sizes[DomainConventions.RequirementFile])
    }

    ; 链：版本 → 方案 → 结果
    chain := []

    if (vCount > 0) {
        versionText := (vMin = vMax) ? "v" vMin : "v" vMin "–v" vMax
        if (vCount < (vMax - vMin + 1)) {
            versionText .= "（" vCount " 份）"
        }
        if (rCount = vCount) {
            versionText .= "↔回复"
        } else if (rCount > 0) {
            versionText .= "（回复 " rCount "）"
        }
        chain.Push(versionText)
    }
    if (hasImpl) {
        chain.Push(DomainConventions.ImplDocFile " " FormatByteSize(sizes[DomainConventions.ImplDocFile]))
    }
    if (hasDone) {
        chain.Push(DomainConventions.ExecutedFile " " FormatByteSize(sizes[DomainConventions.ExecutedFile]))
    }

    text := head
    if (chain.Length > 0) {
        text .= (text = "" ? "" : " → ") JoinText(chain, " → ")
    }

    if (nonStandard.Length > 0) {
        sorted := ThemeTree.SortNames(nonStandard)
        shown := Min(3, sorted.Length)
        namesText := JoinText(Slice(sorted, shown), "、")
        if (sorted.Length > shown) {
            namesText .= "…+" (sorted.Length - shown)
        }
        text .= (text = "" ? "" : " · ") "非标准 " sorted.Length "（" namesText "）"
    }

    if (text = "") {
        text := "（空）"
    }

    return text
}


Slice(items, count) {
    out := []
    Loop Min(count, items.Length) {
        out.Push(items[A_Index])
    }
    return out
}


; ==================== 工具 ====================

JoinText(items, separator) {
    text := ""
    for index, item in items {
        if (index > 1) {
            text .= separator
        }
        text .= item
    }
    return text
}


Repeat(text, count) {
    out := ""
    Loop count {
        out .= text
    }
    return out
}


; 显示宽度：CJK 及全角标点按 2 列算，其余按 1 列。
DisplayWidth(text) {
    width := 0
    Loop Parse, text {
        width += (Ord(A_LoopField) > 0x2E7F) ? 2 : 1
    }
    return width
}


; ==================== 产物 ====================

ResolveOutDir(raw) {
    name := Trim(raw)
    if (name = "") {
        return A_Temp "\AIProcess-Manifest"
    }
    if (RegExMatch(name, "^[A-Za-z]:[\\/]") || SubStr(name, 1, 2) = "\\") {
        return name
    }
    return A_Temp "\AIProcess-Manifest\" name
}


WriteManifest(lines) {
    global OutDir

    text := ""
    if (IsObject(lines)) {
        text := JoinText(lines, "`n") "`n"
    } else {
        text := lines
    }

    if (!DirExist(OutDir)) {
        try DirCreate(OutDir)
    }

    path := OutDir "\manifest.md"
    try {
        FileDelete(path)
    }
    try {
        FileAppend(text, path, "UTF-8")
    } catch {
        fallback := A_Temp "\AIProcess-Manifest-error.md"
        try FileAppend("> 实际写入：" fallback "`n`n" text, fallback, "UTF-8")
    }

    try {
        FileAppend("已写入：" path "`n", "*")
    }
}


Fail(message, code, withUsage := false) {
    text := "错误：" message "`n"
    if (withUsage) {
        text .= "`n" UsageText()
    }
    WriteManifest(text)
    ExitApp(code)
}


UsageText() {
    text := "# 主题清单（ThemeManifest）· 用法`n`n"
    text .= "  ThemeManifest.bat --theme <主题路径>      输出该主题的文件关系清单`n`n"
    text .= "可选：--out <目录>（默认 %TEMP%\AIProcess-Manifest）`n"
    text .= "产物：<目录>\manifest.md；只读、不解析正文。`n"
    text .= "退出码：0 成功 / 1 参数或运行错误。"
    return text
}
