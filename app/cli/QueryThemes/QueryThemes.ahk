#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

; 命令行入口：主题属性卡（只读）。AI 的第二层——一个仓库里有哪些主题。
;
; 用法：QueryThemes.bat --repo <路径> | --all [--archived none|only|all]
;                     [--keyword 词] [--out 目录]
; 产物：<out>\themes.json（数据真相）、<out>\themes.md（人读视图）。
; 成败只认产物文件；退出码 0 成功 / 1 参数或运行错误。

global AppRoot := ""
global OutDir := ""

#Include %A_ScriptDir%\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\modules\core\DataFileUtils.ahk
#Include %A_ScriptDir%\..\..\modules\core\Logger.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DomainConventions.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeStatsReader.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\TopLevelThemeActivity.ahk
#Include %A_ScriptDir%\..\..\modules\business\RepositoryManager.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeCost.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeTree.ahk

OnError(OnQueryError)
SetTimer(OnQueryTimeout, -180000)

Main()


; ==================== 入口 ====================

Main() {
    global AppRoot, OutDir

    OutDir := ResolveOutDir("")

    AppRoot := ResolveAppRoot()
    if (AppRoot = "") {
        Fail("找不到项目根：脚本所在目录向上没有 modules 目录", 1)
    }

    try {
        opts := ParseArgs(A_Args)
    } catch as e {
        Fail("参数错误：" e.Message, 1, true)
    }

    if (opts["help"] || (!opts["all"] && opts["repo"] = "")) {
        WriteText(UsageText())
        ExitApp(0)
    }

    OutDir := ResolveOutDir(opts["out"])

    try {
        InitRepositoryManager()
        repos := ResolveRepos(opts)
        result := BuildThemes(repos, opts)
    } catch as e {
        Fail("运行异常（第 " e.Line " 行）：" e.Message, 1)
    }

    try {
        WriteOutputs(result, opts)
    } catch as e {
        Fail("写产物失败（第 " e.Line " 行）：" e.Message, 1)
    }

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
    opts := Map(
        "repo", "", "all", false, "archived", "all",
        "keyword", "", "out", "", "help", false, "keywordLower", "")

    index := 1
    while (index <= args.Length) {
        name := args[index]
        switch name {
            case "--all":
                opts["all"] := true
            case "--help", "-h":
                opts["help"] := true
            case "--repo", "--archived", "--keyword", "--out":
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

    if (opts["all"] && opts["repo"] != "") {
        throw Error("--repo 与 --all 只能二选一")
    }

    archived := opts["archived"]
    if (archived != "none" && archived != "only" && archived != "all") {
        throw Error("--archived 只能是 none / only / all：" archived)
    }

    opts["keywordLower"] := StrLower(opts["keyword"])
    return opts
}


; ==================== 仓库 ====================

ResolveRepos(opts) {
    global Repositories

    repos := []

    if (opts["all"]) {
        for repo in Repositories {
            repos.Push(Map("name", repo["name"], "path", NormalizePath(repo["path"])))
        }
        return repos
    }

    path := NormalizePath(opts["repo"])
    repos.Push(Map("name", ExtractRepoName(path), "path", path))
    return repos
}


; ==================== 取数 ====================

BuildThemes(repos, opts) {
    themes := []
    missing := []

    for repo in repos {
        if (!DirExist(repo["path"])) {
            missing.Push(repo["path"])
            continue
        }

        try nodes := ThemeTree.ScanAll(repo["path"])
        catch as e {
            missing.Push(repo["path"])
            LogWarn("主题扫描失败 " repo["path"] " " e.Message)
            continue
        }
        for node in nodes {
            if (opts["archived"] = "none" && node["archived"]) {
                continue
            }
            if (opts["archived"] = "only" && !node["archived"]) {
                continue
            }

            PrepareTop(node)
            node["repoName"] := repo["name"]
            node["repoPath"] := repo["path"]

            if (opts["keyword"] != "") {
                matches := []
                topHit := InStr(StrLower(node["name"]), opts["keywordLower"]) ? true : false
                CollectMatches(node, opts["keywordLower"], repo["path"], matches)
                if (!topHit && matches.Length = 0) {
                    continue
                }
                node["matches"] := matches
            }

            themes.Push(Map("node", node, "repo", repo))
        }
    }

    themes := SortThemes(themes)
    return Map("themes", themes, "missing", missing)
}


PrepareTop(node) {
    node["status"] := StatusOf(node["path"])

    activity := TopLevelThemeActivity.Resolve(node["path"], &stats)
    if (IsObject(stats)) {
        node["self"] := BuildSelf(stats)
        if (stats.Has("aggregate") && stats["aggregate"] is Map) {
            node["aggregate"] := BuildAggregate(stats["aggregate"])
        }
    }

    node["lastActive"] := activity.time
    node["activitySource"] := activity.source
}


BuildSelf(stats) {
    self := Map()

    for key in ["rounds", "time", "files", "derived"] {
        if (stats.Has(key) && stats[key] is Map) {
            self[key] := stats[key]
        }
    }

    self["agents"] := SplitAgents(stats.Has("agents") ? stats["agents"] : "")
    return self
}


; aggregate 在 stats.json 里是平的（discussion/execute/files 都是标量）；
; 这里投影成与 self 相同的 rounds/time/files 形状，数值不改。
BuildAggregate(aggregate) {
    out := Map()

    rounds := Map()
    for key in ["discussion", "execute", "rebuild", "unknown"] {
        if (aggregate.Has(key)) {
            rounds[key] := aggregate[key]
        }
    }
    if (rounds.Count > 0) {
        out["rounds"] := rounds
    }

    time := Map()
    for key in ["humanSec", "aiSec", "humanCognitionSec", "gapTotalSec",
                "humanExcludedSec", "aiExcludedSec", "createdAt", "lastActiveAt"] {
        if (aggregate.Has(key)) {
            time[key] := aggregate[key]
        }
    }
    if (time.Count > 0) {
        out["time"] := time
    }

    files := Map()
    if (aggregate.Has("files")) {
        files["total"] := aggregate["files"]
    }
    for key in ["humanFiles", "aiFiles", "humanChars", "aiChars"] {
        if (aggregate.Has(key)) {
            files[key] := aggregate[key]
        }
    }
    if (files.Count > 0) {
        out["files"] := files
    }

    return out
}


SplitAgents(value) {
    agents := []

    ; 旧统计是换行分隔的字符串，新统计是数组，两种都吃。
    if (IsObject(value)) {
        for item in value {
            text := Trim(String(item))
            if (text != "") {
                agents.Push(text)
            }
        }
        return agents
    }

    text := Trim(String(value))
    if (text = "") {
        return agents
    }
    for line in StrSplit(text, "`n", "`r") {
        line := Trim(line)
        if (line != "") {
            agents.Push(line)
        }
    }
    return agents
}


StatusOf(nodePath) {
    if (FileExist(nodePath "\" DomainConventions.ExecutedFile)) {
        return "有已实施"
    }
    if (FileExist(nodePath "\" DomainConventions.ImplDocFile)) {
        return "有实施文档"
    }
    if (FileExist(nodePath "\" DomainConventions.RequirementFile)) {
        return "仅需求"
    }
    return "无需求"
}


; ==================== 关键词 ====================

; 子孙命中：跳过纯数字名（微调编号），记录相对路径。
CollectMatches(node, keyword, repoPath, matches) {
    for child in node["children"] {
        name := child["name"]
        if (!RegExMatch(name, "^\d+$") && InStr(StrLower(name), keyword)) {
            matches.Push(ThemeTree.RelPath(repoPath, child["path"]))
        }
        CollectMatches(child, keyword, repoPath, matches)
    }
}


; ==================== 排序 ====================

SortThemes(themes) {
    sorted := []
    for item in themes {
        index := 1
        while (index <= sorted.Length && CompareTheme(sorted[index], item) <= 0) {
            index++
        }
        sorted.InsertAt(index, item)
    }
    return sorted
}


; 最近活动降序；无活动的排后；同值按完整路径升序。
CompareTheme(a, b) {
    la := a["node"]["lastActive"]
    lb := b["node"]["lastActive"]

    if (la = lb) {
        return StrCompare(a["node"]["path"], b["node"]["path"], true)
    }
    if (la = "") {
        return 1
    }
    if (lb = "") {
        return -1
    }
    return -StrCompare(la, lb, true)
}


; ==================== 产物 ====================

WriteOutputs(result, opts) {
    global OutDir

    if (!DirExist(OutDir)) {
        DirCreate(OutDir)
    }

    themes := result["themes"]
    missing := result["missing"]

    WriteJson(themes, missing, opts)
    WriteMarkdown(themes, missing, opts)
}


WriteJson(themes, missing, opts) {
    global OutDir

    root := Map(
        "generatedAt", FormatTime(, "yyyy-MM-dd HH:mm"),
        "keyword", opts["keyword"])

    if (!opts["all"] && themes.Length > 0) {
        root["repo"] := Map("name", themes[1]["repo"]["name"], "path", themes[1]["repo"]["path"])
    }

    items := []
    for item in themes {
        items.Push(ThemeJson(item["node"], item["repo"], opts["all"]))
    }
    root["themes"] := items

    if (missing.Length > 0) {
        root["missingRepos"] := missing
    }

    JSON.EscapeUnicode := false
    text := JSON.Dump(root, 0)
    path := OutDir "\themes.json"
    FileOpen(path, "w", "UTF-8-RAW").Write(text)
}


ThemeJson(node, repo, includeRepo) {
    item := Map(
        "name", node["name"],
        "level", node["level"],
        "archived", node["archived"],
        "status", node["status"],
        "activitySource", node["activitySource"],
        "path", node["path"],
        "relPath", ThemeTree.RelPath(repo["path"], node["path"]))

    if (includeRepo) {
        item["repo"] := Map("name", repo["name"], "path", repo["path"])
    }
    if (node.Has("self")) {
        item["self"] := node["self"]
    }
    if (node.Has("aggregate")) {
        item["aggregate"] := node["aggregate"]
    }
    if (node.Has("matches") && node["matches"].Length > 0) {
        item["matches"] := node["matches"]
    }

    item["children"] := ChildrenJson(node["children"], repo["path"])
    return item
}


ChildrenJson(children, repoPath) {
    out := []
    for child in children {
        item := Map(
            "name", child["name"],
            "level", child["level"],
            "relPath", ThemeTree.RelPath(repoPath, child["path"]))
        item["children"] := ChildrenJson(child["children"], repoPath)
        out.Push(item)
    }
    return out
}


WriteMarkdown(themes, missing, opts) {
    lines := []
    title := opts["all"] ? "全部仓库" : (themes.Length > 0 ? themes[1]["repo"]["name"] : "未命中")
    lines.Push("# 主题属性卡 · " title " · 快照 " FormatTime(, "yyyy-MM-dd HH:mm"))
    lines.Push("")
    lines.Push("口径：轮=讨/执/建/未；时间秒；文件=总/人/机；字数=人/AI；均=秒/轮；最长=秒；无“合”的是叶子，“自”即总数")

    for path in missing {
        lines.Push("")
        lines.Push("注意：仓库路径不存在或无法完整读取——" path)
    }

    if (themes.Length = 0) {
        lines.Push("")
        lines.Push("未命中。")
    }

    for item in themes {
        RenderTheme(item["node"], item["repo"], opts["all"], lines)
    }

    WriteText(lines)
}


RenderTheme(node, repo, includeRepo, lines) {
    prefix := includeRepo ? repo["name"] " / " : ""
    archivedText := node["archived"] ? "是" : "否"
    line := prefix node["name"] " [级别=" node["level"] " 归档=" archivedText " 状态=" node["status"] "] 路径 " node["path"]
    line .= " 最近活动 " (node["lastActive"] = "" ? "未知" : node["lastActive"]) " (" node["activitySource"] ")"

    if (node.Has("self")) {
        line .= " 自 " SelfFields(node["self"])
    }
    if (node["children"].Length > 0 && node.Has("aggregate")) {
        line .= " · 合 " AggregateFields(node["aggregate"])
    }

    lines.Push(line)

    if (node.Has("matches")) {
        matches := node["matches"]
        shown := Min(3, matches.Length)
        Loop shown {
            lines.Push("  * 命中 " matches[A_Index])
        }
        if (matches.Length > shown) {
            lines.Push("  * 另 " (matches.Length - shown) " 处")
        }
    }

    RenderChildren(node["children"], 1, lines)
}


RenderChildren(children, depth, lines) {
    indent := ""
    Loop depth {
        indent .= "  "
    }

    numericMicros := []

    for child in children {
        if (child["level"] = "微调" && RegExMatch(child["name"], "^\d+$") && child["children"].Length = 0) {
            numericMicros.Push(child["name"])
            continue
        }

        lines.Push(indent child["level"] " " child["name"])
        RenderChildren(child["children"], depth + 1, lines)
    }

    if (numericMicros.Length > 0) {
        lines.Push(indent "微调 " numericMicros.Length "（" JoinText(numericMicros, "/") "）")
    }
}


SelfFields(self) {
    parts := []

    if (self.Has("rounds")) {
        rounds := self["rounds"]
        if (HasAll(rounds, ["discussion", "execute", "rebuild", "unknown"])) {
            parts.Push("轮[讨" rounds["discussion"] " 执" rounds["execute"] " 建" rounds["rebuild"] " 未" rounds["unknown"] "]")
        }
    }

    if (self.Has("time")) {
        time := self["time"]
        if (time.Has("humanSec")) {
            parts.Push("人时" time["humanSec"])
        }
        if (time.Has("aiSec")) {
            parts.Push("机时" time["aiSec"])
        }
        if (time.Has("humanCognitionSec")) {
            parts.Push("认知" time["humanCognitionSec"])
        }
        if (time.Has("gapTotalSec")) {
            parts.Push("轮间" time["gapTotalSec"])
        }
        if (time.Has("wallClockSec")) {
            parts.Push("墙钟" time["wallClockSec"])
        }
        if (HasAll(time, ["humanExcludedSec", "aiExcludedSec"])) {
            parts.Push("剔除[人" time["humanExcludedSec"] " AI" time["aiExcludedSec"] "]")
        }
    }

    if (self.Has("files")) {
        files := self["files"]
        if (HasAll(files, ["total", "humanFiles", "aiFiles"])) {
            parts.Push("文件[总" files["total"] " 人" files["humanFiles"] " 机" files["aiFiles"] "]")
        }
        if (HasAll(files, ["humanChars", "aiChars"])) {
            parts.Push("字数[人" files["humanChars"] " AI" files["aiChars"] "]")
        }
    }

    if (self.Has("derived")) {
        derived := self["derived"]
        if (HasAll(derived, ["avgHumanSec", "avgAiSec"])) {
            parts.Push("均[人" derived["avgHumanSec"] " AI" derived["avgAiSec"] "]")
        }
        if (derived.Has("longestRound") && IsObject(derived["longestRound"]) && derived["longestRound"].Has("sec")) {
            parts.Push("最长" derived["longestRound"]["sec"])
        }
    }

    if (self.Has("agents") && self["agents"].Length > 0) {
        parts.Push("Agent[" JoinText(self["agents"], ", ") "]")
    }

    return JoinText(parts, " ")
}


AggregateFields(aggregate) {
    parts := []

    if (aggregate.Has("rounds")) {
        rounds := aggregate["rounds"]
        if (HasAll(rounds, ["discussion", "execute", "rebuild", "unknown"])) {
            parts.Push("轮[讨" rounds["discussion"] " 执" rounds["execute"] " 建" rounds["rebuild"] " 未" rounds["unknown"] "]")
        }
    }

    if (aggregate.Has("time")) {
        time := aggregate["time"]
        if (time.Has("humanSec")) {
            parts.Push("人时" time["humanSec"])
        }
        if (time.Has("aiSec")) {
            parts.Push("机时" time["aiSec"])
        }
        if (time.Has("humanCognitionSec")) {
            parts.Push("认知" time["humanCognitionSec"])
        }
        if (time.Has("gapTotalSec")) {
            parts.Push("轮间" time["gapTotalSec"])
        }
        if (HasAll(time, ["humanExcludedSec", "aiExcludedSec"])) {
            parts.Push("剔除[人" time["humanExcludedSec"] " AI" time["aiExcludedSec"] "]")
        }
    }

    if (aggregate.Has("files")) {
        files := aggregate["files"]
        if (HasAll(files, ["total", "humanFiles", "aiFiles"])) {
            parts.Push("文件[总" files["total"] " 人" files["humanFiles"] " 机" files["aiFiles"] "]")
        }
        if (HasAll(files, ["humanChars", "aiChars"])) {
            parts.Push("字数[人" files["humanChars"] " AI" files["aiChars"] "]")
        }
    }

    return JoinText(parts, " ")
}


HasAll(object, keys) {
    for key in keys {
        if (!object.Has(key)) {
            return false
        }
    }
    return true
}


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


; ==================== 写盘 ====================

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


ResolveOutDir(raw) {
    name := Trim(raw)
    if (name = "") {
        return A_Temp "\AIProcess-Themes"
    }
    if (RegExMatch(name, "^[A-Za-z]:[\\/]") || SubStr(name, 1, 2) = "\\") {
        return name
    }
    return A_Temp "\AIProcess-Themes\" name
}


WriteText(lines) {
    global OutDir

    text := ""
    if (IsObject(lines)) {
        text := JoinText(lines, "`n") "`n"
    } else {
        text := lines
    }

    dir := OutDir
    if (!DirExist(dir)) {
        try DirCreate(dir)
    }

    path := dir "\themes.md"
    try {
        FileDelete(path)
    }
    try {
        FileAppend(text, path, "UTF-8")
    } catch {
        fallback := A_Temp "\AIProcess-Themes-error.md"
        try FileAppend("> 实际写入：" fallback "`n`n" text, fallback, "UTF-8")
    }

    try {
        FileAppend("已写入：" dir "\themes.json / themes.md`n", "*")
    }
}


Fail(message, code, withUsage := false) {
    text := "错误：" message "`n"
    if (withUsage) {
        text .= "`n" UsageText()
    }
    WriteText(text)
    ExitApp(code)
}


UsageText() {
    text := "# 主题属性卡（QueryThemes）· 用法`n`n"
    text .= "  QueryThemes.bat --repo <仓库路径>          一个仓库`n"
    text .= "  QueryThemes.bat --all                      全部登记仓库`n"
    text .= "  QueryThemes.bat --repo X --keyword 短信    只匹配名称，命中子孙时回顶级行`n`n"
    text .= "可选：--archived none|only|all（默认 all）、--out <目录>（默认 %TEMP%\\AIProcess-Themes）`n"
    text .= "产物：<目录>\\themes.json（数据）、<目录>\\themes.md（视图）`n"
    text .= "退出码：0 成功 / 1 参数或运行错误。"
    return text
}
