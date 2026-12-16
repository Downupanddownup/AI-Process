#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

; 命令行入口：需求成本的只读查询。窗口是同一个读模型的另一个出口，这里不复制它的格式化。
;
; 用法：QueryThemeCost.bat [参数...]；无参调用打印用法。
; 产物：--out 指定的文件，缺省 %TEMP%\AIProcess-Cost\latest.md。
; 成败只认产物文件：成功是报告，失败是错误说明；退出码 0 成功 / 1 参数或运行错误 / 2 主题未命中或重名。

global AppRoot := ""
global OutPath := ""

#Include %A_ScriptDir%\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\modules\core\DataFileUtils.ahk
#Include %A_ScriptDir%\..\..\modules\core\Logger.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DomainConventions.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeStatsReader.ahk
#Include %A_ScriptDir%\..\..\modules\business\RepositoryManager.ahk
#Include %A_ScriptDir%\..\..\modules\business\summary\ThemePathUtils.ahk
#Include %A_ScriptDir%\..\..\modules\business\HistoryIndexManager.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemeCost.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\ThemePeriodCost.ahk
#Include %A_ScriptDir%\..\..\modules\business\services\DailyCostTotals.ahk

class QueryAbort extends Error {
    __New(message, code := 1) {
        super.__New(message)
        this.Code := code
    }
}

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
        query := ParseQueryArgs(A_Args)
    } catch as e {
        Fail("参数错误：" e.Message, 1, true)
    }

    OutPath := ResolveOutPath(query["out"])
    if (DirExist(OutPath)) {
        badPath := OutPath
        OutPath := A_Temp "\AIProcess-Cost-latest.md"
        Fail("产物路径是个目录：" badPath, 1)
    }

    if (query["help"]) {
        prefix := query["noFilter"]
            ? "没有筛选条件：全库列表不给（会把整个库读进上下文）。加 --from 或 --path 或 --theme；只要总数就加 --total。`n`n"
            : ""
        WriteReport(prefix UsageText())
        ExitApp(0)
    }

    try {
        rows := ThemeCost.LoadRows()
        if (query["theme"] != "") {
            report := query["daily"] ? BuildCostDaily(rows, query, query["theme"]) : BuildCostDetail(rows, query)
        } else if (query["daily"]) {
            if (query["from"] = "") {
                throw QueryAbort("--daily 需要 --from：按天只在区间内成立", 1)
            }
            report := BuildCostDaily(rows, query, "")
        } else {
            report := BuildCostList(rows, query)
        }
    } catch as e {
        code := (e is QueryAbort) ? e.Code : 1
        message := (e is QueryAbort) ? e.Message : e.Message "（第 " e.Line " 行）"
        Fail(message, code)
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

ParseQueryArgs(args) {
    query := Map(
        "from", "", "to", "", "path", "", "theme", "",
        "daily", false, "total", false, "rows", 100, "out", "",
        "help", false, "noFilter", false)

    if (args.Length = 0) {
        query["help"] := true
        return query
    }

    index := 1
    while (index <= args.Length) {
        name := args[index]
        switch name {
            case "--daily":
                query["daily"] := true
            case "--total":
                query["total"] := true
            case "--help", "-h":
                query["help"] := true
            case "--from", "--to", "--path", "--theme", "--rows", "--out":
                if (index = args.Length) {
                    throw Error("参数 " name " 后面缺少值")
                }
                index += 1
                query[SubStr(name, 3)] := Trim(args[index])
            default:
                throw Error("不认识的参数：" name)
        }
        index += 1
    }

    if (query["help"]) {
        return query
    }

    if (query["from"] != "") {
        query["from"] := NormalizeQueryDay(query["from"], "--from")
    }
    if (query["to"] != "") {
        query["to"] := NormalizeQueryDay(query["to"], "--to")
    } else if (query["from"] != "") {
        query["to"] := FormatTime(, "yyyy-MM-dd")
    }
    if (query["from"] != "" && StrCompare(query["from"], query["to"]) > 0) {
        throw Error("--from 晚于 --to：" query["from"] " > " query["to"])
    }

    query["rows"] := NormalizeQueryRows(query["rows"])

    ; 需求约束：不允许无筛选的全量查询。只要总数（--total）例外——输出只有两行。
    if (query["from"] = "" && query["path"] = "" && query["theme"] = "" && !query["total"]) {
        query["help"] := true
        query["noFilter"] := true
    }
    return query
}


NormalizeQueryDay(value, flag) {
    text := Trim(value)
    if (!RegExMatch(text, "^(\d{4})-(\d{1,2})-(\d{1,2})$", &parts)) {
        throw Error(flag " 需要 yyyy-MM-dd：" text)
    }
    year := Integer(parts[1])
    month := Integer(parts[2])
    day := Integer(parts[3])
    if (month < 1 || month > 12 || day < 1 || day > 31) {
        throw Error(flag " 不是合法日期：" text)
    }
    return Format("{:04d}-{:02d}-{:02d}", year, month, day)
}


NormalizeQueryRows(value) {
    text := Trim(String(value))
    if (!RegExMatch(text, "^\d+$")) {
        throw Error("--rows 需要正整数：" text)
    }
    return Integer(text)
}


; 脚本在 app/cli/CostQuery/ 下，向上找含 modules 的目录即 app 根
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


; ==================== 列表 ====================

BuildCostList(rows, query) {
    period := (query["from"] != "")
    startDay := query["from"]
    endDay := query["to"]

    candidates := []
    for row in rows {
        if (query["path"] != "" && !InStr(row["path"], query["path"])) {
            continue
        }
        candidates.Push(row)
    }

    merged := []
    gapSec := 0
    gapUnits := 0
    mismatchRows := 0

    if (period) {
        for row in candidates {
            totals := ThemePeriodCost.PeriodTotals(row["path"], startDay, endDay)
            if (!IsObject(totals)) {
                continue
            }
            gapSec += totals["gapSec"]
            gapUnits += totals["gapUnits"]
            if (totals["fileMismatch"]) {
                mismatchRows += 1
            }
            ; 区间内没有轮次的主题不出现（与窗口期内模式同一条规则）
            if (totals["rounds"] = 0 && totals["totalSec"] <= 0) {
                continue
            }
            merged.Push(MergePeriodRow(row, totals))
        }
    } else {
        merged := candidates
    }

    sortKey := period ? "period_totalSec" : "totalSec"
    sorted := ThemeCost.SortRows(merged, sortKey, true)

    limit := query["rows"]
    shown := sorted
    truncated := false
    if (limit > 0 && sorted.Length > limit) {
        shown := []
        position := 1
        while (position <= limit && position <= sorted.Length) {
            shown.Push(sorted[position])
            position += 1
        }
        truncated := true
    }

    text := ""
    text .= "# 需求成本 · " (period ? startDay " ~ " endDay : "全生命周期（累计口径）") "`n`n"
    text .= (period ? ScopeNotePeriod() : ScopeNoteAll()) "`n"
    text .= CheckLine(period, sorted, gapUnits, gapSec, mismatchRows) "`n`n"

    if (!query["total"]) {
        columns := period ? ListColumnsPeriod() : ListColumnsAll()
        text .= RenderTable(columns, shown) "`n"
        if (truncated) {
            text .= "已显示 " shown.Length " / 共 " sorted.Length " 行；合计按 " sorted.Length " 行算`n"
        }
        text .= "`n"
    }

    if (period) {
        text .= SumLinePeriod(sorted) "`n"
    }
    text .= SumLineAll(sorted) "`n"
    return text
}


MergePeriodRow(row, totals) {
    merged := row.Clone()
    merged["period_totalSec"] := totals["totalSec"]
    merged["period_cognitionSec"] := totals["cognitionSec"]
    merged["period_aiSec"] := totals["aiSec"]
    merged["period_rounds"] := totals["rounds"]
    merged["period_humanChars"] := totals["humanChars"]
    merged["period_aiChars"] := totals["aiChars"]
    merged["period_files"] := totals["files"]
    merged["period_fileMismatch"] := totals["fileMismatch"] ? 1 : 0
    merged["period_visits"] := totals["visits"]
    merged["period_activeDays"] := totals["activeDays"]
    merged["period_lastActive"] := totals["lastActive"]
    return merged
}


ListColumnsPeriod() {
    return [
        Column("需求", "name")
        , Column("项目", "project")
        , Column("期内合计(秒)", "period_totalSec")
        , Column("期内认知(秒)", "period_cognitionSec")
        , Column("期内AI(秒)", "period_aiSec")
        , Column("期内轮次", "period_rounds")
        , Column("期内字数人", "period_humanChars")
        , Column("期内字数AI", "period_aiChars")
        , Column("期内新建文件数", "period_files")
        , Column("期内文件对账", "period_fileMismatch")
        , Column("期内访问", "period_visits")
        , Column("期内活跃天", "period_activeDays")
        , Column("期内最后活动", "period_lastActive")
        , Column("累计合计(秒)", "totalSec")
        , Column("累计轮次", "rounds")
        , Column("累计文件数", "files")
        , Column("累计跨度天", "spanDays")
        , Column("累计访问", "visits")
        , Column("子主题数", "children")
        , Column("统计时间", "computedAt")]
}


ListColumnsAll() {
    return [
        Column("需求", "name")
        , Column("项目", "project")
        , Column("合计(秒)", "totalSec")
        , Column("认知(秒)", "cognitionSec")
        , Column("AI(秒)", "aiSec")
        , Column("轮次", "rounds")
        , Column("字数人", "humanChars")
        , Column("字数AI", "aiChars")
        , Column("文件数", "files")
        , Column("子主题数", "children")
        , Column("跨度天", "spanDays")
        , Column("访问", "visits")
        , Column("最后活动", "lastActive")
        , Column("统计时间", "computedAt")]
}


Column(title, key) {
    return Map("title", title, "key", key)
}


SumLinePeriod(rows) {
    total := 0, cog := 0, ai := 0, rounds := 0, humanChars := 0, aiChars := 0
    files := 0, visits := 0

    for row in rows {
        total += ToNum(RowValue(row, "period_totalSec"))
        cog += ToNum(RowValue(row, "period_cognitionSec"))
        ai += ToNum(RowValue(row, "period_aiSec"))
        rounds += ToNum(RowValue(row, "period_rounds"))
        humanChars += ToNum(RowValue(row, "period_humanChars"))
        aiChars += ToNum(RowValue(row, "period_aiChars"))
        files += ToNum(RowValue(row, "period_files"))
        visits += ToNum(RowValue(row, "period_visits"))
    }

    text := "合计(期内) 合计秒=" total " 认知秒=" cog " AI秒=" ai
    text .= " 轮次=" rounds " 字数人=" humanChars " 字数AI=" aiChars
    text .= " 新建文件数=" files " 访问=" visits
    return text
}


SumLineAll(rows) {
    totals := ThemeCost.SumRows(rows)
    text := "合计(累计) 合计秒=" totals["totalSec"] " 认知秒=" totals["cognitionSec"]
    text .= " AI秒=" totals["aiSec"] " 轮次=" totals["rounds"]
    text .= " 字数人=" totals["humanChars"] " 字数AI=" totals["aiChars"]
    text .= " 文件数=" totals["files"] " 子主题=" totals["children"] " 访问=" totals["visits"]
    return text
}


ScopeNotePeriod() {
    return "口径：合计 = 人时 + 机时（机时可在另一条线上并行，能超过墙钟）；"
        . "期内 = 区间内轮次（按发送日归日，父只取自身轮次）；"
        . "累计 = 统计快照（全生命周期、含子主题）。期内与累计不可相减："
        . "累计含归不了日的旧单元，也可能落后于统计之后的轮次，两侧都可能偏。"
}


ScopeNoteAll() {
    return "口径：合计 = 人时 + 机时（机时可在另一条线上并行，能超过墙钟）；"
        . "累计 = 统计快照（全生命周期、含子主题）。"
}


CheckLine(period, displayRows, gapUnits, gapSec, mismatchRows) {
    text := "体检：行 " displayRows.Length
    if (period) {
        if (gapUnits > 0) {
            text .= " · 缺口 " gapUnits " 单元 / " gapSec " 秒"
        }
        if (mismatchRows > 0) {
            text .= " · 文件对账异常 " mismatchRows " 行"
        }
    }
    snapshot := SnapshotRange(displayRows)
    if (snapshot != "") {
        text .= " · 快照 " snapshot
    }
    return text
}


SnapshotRange(rows) {
    first := ""
    last := ""
    for row in rows {
        value := RowValue(row, "computedAt")
        if (value = "") {
            continue
        }
        if (first = "" || StrCompare(value, first) < 0) {
            first := value
        }
        if (last = "" || StrCompare(value, last) > 0) {
            last := value
        }
    }
    if (first = "") {
        return ""
    }
    return (first = last) ? first : first " ~ " last
}


; ==================== 明细 ====================

BuildCostDetail(rows, query) {
    found := FindTheme(rows, query["theme"])
    if (found["candidates"].Length > 1) {
        throw QueryAbort(CandidatesText("匹配到多个主题", found["candidates"], query["theme"]), 2)
    }
    if (!IsObject(found["row"])) {
        throw QueryAbort(NotFoundText(rows, query["theme"]), 2)
    }

    row := found["row"]
    root := ThemeCost.BuildTree(row["path"])
    if (!IsObject(root)) {
        throw QueryAbort("该需求没有可用的统计数据：" row["path"], 2)
    }

    text := ""
    text .= "## " row["name"] " — 累计口径`n`n"
    text .= "路径：" row["path"] "`n"
    if (query["from"] != "") {
        text .= "（时间参数不生效：明细恒为累计口径）`n"
    }
    text .= "`n指标：" MetricLine(root) "`n`n"

    nodes := []
    FlattenCostNodes(root, 0, nodes)
    text .= "### 成本树`n`n"
    text .= RenderTable(TreeColumns(), nodes) "`n"

    text .= "`n### 按天（该节点及其子主题）`n`n"
    text .= RenderTable(DayColumns(), DayRows(root)) "`n"
    return text
}


MetricLine(node) {
    rounds := node["roundD"] + node["roundE"] + node["roundR"] + node["roundU"]
    span := ThemeCost.SpanDays(node["createdAt"], node["lastActiveAt"])

    text := "合计秒=" node["total"]
    text .= " 认知秒=" node["cognitionSec"]
    text .= " AI秒=" node["aiSec"]
    text .= " 自身秒=" node["self"]
    text .= " 轮次=" rounds
    text .= " 轮间间隔秒=" node["gapSec"]
    text .= " 剔除人秒=" node["exclHumanSec"]
    text .= " 剔除AI秒=" node["exclAiSec"]
    text .= " 剔除次数=" node["exclCount"]
    text .= " 人字数=" node["humanChars"]
    text .= " AI字数=" node["aiChars"]
    text .= " 文件数=" node["humanFiles"] + node["aiFiles"]
    text .= " 跨度天=" Format("{:.2f}", span)
    text .= " 首个活动=" node["createdAt"]
    text .= " 最后活动=" node["lastActiveAt"]
    text .= " Agent=" (node["agents"] = "" ? "-" : node["agents"])
    text .= " 统计时间=" node["computedAt"]
    return text
}


FlattenCostNodes(node, depth, list) {
    list.Push(Map(
        "depth", depth
        , "node", node["name"]
        , "selfSec", node["self"]
        , "totalSec", node["total"]
        , "reworkSec", node["reworkSec"]
        , "cognitionSec", node["cognitionSec"]
        , "aiSec", node["aiSec"]
        , "rounds", node["roundD"] + node["roundE"] + node["roundR"] + node["roundU"]
        , "humanChars", node["humanChars"]
        , "aiChars", node["aiChars"]
        , "files", node["humanFiles"] + node["aiFiles"]
        , "dayCount", node["days"].Count
        , "createdAt", node["createdAt"]
        , "lastActiveAt", node["lastActiveAt"]))

    if (depth >= 10) {
        return
    }
    for child in node["children"] {
        FlattenCostNodes(child, depth + 1, list)
    }
}


TreeColumns() {
    return [
        Column("层级", "depth")
        , Column("节点", "node")
        , Column("自身秒", "selfSec")
        , Column("合计秒", "totalSec")
        , Column("返工秒", "reworkSec")
        , Column("认知秒", "cognitionSec")
        , Column("AI秒", "aiSec")
        , Column("轮次", "rounds")
        , Column("人字数", "humanChars")
        , Column("AI字数", "aiChars")
        , Column("文件数", "files")
        , Column("活跃天", "dayCount")
        , Column("首个活动", "createdAt")
        , Column("最后活动", "lastActiveAt")]
}


DayColumns() {
    return [
        Column("日期", "day")
        , Column("合计(秒)", "sec")]
}


; 节点的按天（已含子主题，由 ThemeCost.BuildNode 合并）
DayRows(node) {
    rows := []
    days := node["days"]
    for day, seconds in days {
        rows.Push(Map("day", day, "sec", seconds))
    }
    SortDayRows(rows)
    return rows
}


SortDayRows(rows) {
    count := rows.Length
    if (count < 2) {
        return
    }
    Loop count - 1 {
        position := A_Index + 1
        item := rows[position]
        cursor := position - 1
        while (cursor >= 1 && StrCompare(rows[cursor]["day"], item["day"]) > 0) {
            rows[cursor + 1] := rows[cursor]
            cursor -= 1
        }
        rows[cursor + 1] := item
    }
}


; ==================== 按天 ====================

BuildCostDaily(rows, query, themeNeedle) {
    startDay := query["from"]
    endDay := query["to"]

    subset := rows
    title := "# 需求成本 · 按天 · " startDay " ~ " endDay

    if (themeNeedle != "") {
        found := FindTheme(rows, themeNeedle)
        if (found["candidates"].Length > 1) {
            throw QueryAbort(CandidatesText("匹配到多个主题", found["candidates"], themeNeedle), 2)
        }
        if (!IsObject(found["row"])) {
            throw QueryAbort(NotFoundText(rows, themeNeedle), 2)
        }
        subset := [found["row"]]
        title := "# 需求成本 · 按天 · " found["row"]["name"] " · " startDay " ~ " endDay
    } else if (query["path"] != "") {
        filtered := []
        for row in rows {
            if (InStr(row["path"], query["path"])) {
                filtered.Push(row)
            }
        }
        subset := filtered
    }

    dayRows := DailyCostTotals.Build(ThemePathsOf(subset), startDay, endDay)

    text := title "`n`n"
    text .= "口径：期内 = 区间内轮次（按发送日归日）；只列有轮次的天。合计 = 人时 + 机时，双 Agent 时两条线并行，合计会超过墙钟。`n"
    text .= "体检：行 " dayRows.Length " · 范围 " subset.Length " 个需求`n`n"

    if (dayRows.Length = 0) {
        text .= "该区间内没有轮次记录。`n"
        return text
    }

    text .= RenderTable(DailyColumns(), dayRows) "`n`n"
    text .= SumLineDaily(dayRows) "`n"
    return text
}


ThemePathsOf(rows) {
    paths := []
    for row in rows {
        paths.Push(row["path"])
    }
    return paths
}


DailyColumns() {
    return [
        Column("日期", "day")
        , Column("合计(秒)", "totalSec")
        , Column("认知(秒)", "cog")
        , Column("AI(秒)", "ai")
        , Column("轮次", "rounds")
        , Column("字数人", "hc")
        , Column("字数AI", "ac")]
}


SumLineDaily(rows) {
    total := 0, cog := 0, ai := 0, rounds := 0, humanChars := 0, aiChars := 0
    for row in rows {
        total += ToNum(row["totalSec"])
        cog += ToNum(row["cog"])
        ai += ToNum(row["ai"])
        rounds += ToNum(row["rounds"])
        humanChars += ToNum(row["hc"])
        aiChars += ToNum(row["ac"])
    }
    text := "合计 合计秒=" total " 认知秒=" cog " AI秒=" ai
    text .= " 轮次=" rounds " 字数人=" humanChars " 字数AI=" aiChars
    return text
}


; ==================== 主题定位 ====================

FindTheme(rows, needle) {
    exact := [], byPath := [], partial := []
    for row in rows {
        if (row["name"] = needle) {
            exact.Push(row)
        }
        if (InStr(row["path"], needle)) {
            byPath.Push(row)
        }
        if (InStr(row["name"], needle) || InStr(row["project"], needle)) {
            partial.Push(row)
        }
    }

    result := Map("row", 0, "candidates", [])
    if (exact.Length = 1) {
        result["row"] := exact[1]
        return result
    }
    if (exact.Length > 1) {
        result["candidates"] := exact
        return result
    }
    if (byPath.Length = 1) {
        result["row"] := byPath[1]
        return result
    }
    if (byPath.Length > 1) {
        result["candidates"] := byPath
        return result
    }
    if (partial.Length = 1) {
        result["row"] := partial[1]
        return result
    }
    result["candidates"] := partial
    return result
}


CandidatesText(headline, candidates, needle) {
    text := headline "（--theme " needle "）——请用 --path 指定唯一路径。`n`n"
    rows := []
    count := 0
    for row in candidates {
        count += 1
        if (count > 10) {
            break
        }
        rows.Push(Map("name", row["name"], "project", row["project"]
            , "lastActive", row["lastActive"], "path", row["path"]))
    }
    text .= RenderTable([
        Column("需求", "name"), Column("项目", "project")
        , Column("最后活动", "lastActive"), Column("路径", "path")], rows) "`n"
    text .= "共 " candidates.Length " 个候选，上面列了前 " rows.Length " 个。"
    return text
}


NotFoundText(rows, needle) {
    text := "未找到主题（--theme " needle "）。`n`n"

    ranked := []
    for row in rows {
        ranked.Push(Map("row", row, "score", CommonPrefixLength(row["name"], needle)))
    }
    SortRanked(ranked)

    showcase := []
    count := 0
    for item in ranked {
        count += 1
        if (count > 5) {
            break
        }
        row := item["row"]
        showcase.Push(Map("name", row["name"], "project", row["project"], "path", row["path"]))
    }

    if (showcase.Length > 0) {
        text .= "最接近的候选：`n`n"
        text .= RenderTable([
            Column("需求", "name"), Column("项目", "project"), Column("路径", "path")], showcase) "`n"
    }
    text .= "也可以先用 --path 收窄范围再看列表。"
    return text
}


CommonPrefixLength(a, b) {
    limit := (StrLen(a) < StrLen(b)) ? StrLen(a) : StrLen(b)
    index := 1
    while (index <= limit && SubStr(a, index, 1) = SubStr(b, index, 1)) {
        index += 1
    }
    return index - 1
}


SortRanked(items) {
    count := items.Length
    if (count < 2) {
        return
    }
    Loop count - 1 {
        position := A_Index + 1
        item := items[position]
        cursor := position - 1
        while (cursor >= 1 && items[cursor]["score"] < item["score"]) {
            items[cursor + 1] := items[cursor]
            cursor -= 1
        }
        items[cursor + 1] := item
    }
}


; ==================== 输出 ====================

RenderTable(columns, rows) {
    head := "|"
    for column in columns {
        head .= " " column["title"] " |"
    }
    rule := "|"
    for column in columns {
        rule .= "---|"
    }

    text := head "`n" rule "`n"
    for row in rows {
        line := "|"
        for column in columns {
            line .= " " CellText(RowValue(row, column["key"])) " |"
        }
        text .= line "`n"
    }
    return text
}


RowValue(row, key) {
    return row.Has(key) ? row[key] : ""
}


CellText(value) {
    if (value = "") {
        return "0"
    }
    if (!IsNumber(value)) {
        return String(value)
    }
    if (IsInteger(value)) {
        return String(value)
    }
    return Format("{:.2f}", value)
}


ToNum(value) {
    if (value = "" || !IsNumber(value)) {
        return 0
    }
    return value + 0
}


; 产物路径：空 → 临时目录固定名；相对 → 临时目录下（不跟当前目录走，否则会往主题目录里丢文件）；绝对 → 原样。
ResolveOutPath(raw) {
    name := Trim(raw)
    if (name = "") {
        return A_Temp "\AIProcess-Cost\latest.md"
    }
    if (RegExMatch(name, "^[A-Za-z]:[\\/]") || SubStr(name, 1, 2) = "\\") {
        return name
    }
    return A_Temp "\AIProcess-Cost\" name
}


; 路径是否落在项目根内（AppRoot 的上一级）。落在里面不拦，只提示——留档是正当用法。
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
        OutPath := A_Temp "\AIProcess-Cost-latest.md"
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
    text := "# 需求成本查询 · 用法`n`n"
    text .= "三种问法：`n"
    text .= "  这段时间花了多少：  QueryThemeCost.bat --from 2026-10-01`n"
    text .= "  哪个需求烧钱：      QueryThemeCost.bat --from 2026-10-01 --rows 30`n"
    text .= "  哪天花得最多：      QueryThemeCost.bat --daily --from 2026-10-01 --to 2026-10-31`n"
    text .= "  这个需求为什么贵：  QueryThemeCost.bat --theme 检查短信是否遗漏`n`n"
    text .= "参数：`n"
    text .= "  --from yyyy-MM-dd   区间起点；不给即全生命周期（累计口径）`n"
    text .= "  --to   yyyy-MM-dd   区间终点；缺省=今天`n"
    text .= "  --path 子串         路径筛选`n"
    text .= "  --theme 名称/项目/路径子串   看一个需求的明细；配 --daily 看它的按天`n"
    text .= "  --daily             按天汇总（需 --from）`n"
    text .= "  --total             只要合计行`n"
    text .= "  --rows N            行数上限，默认 100`n"
    text .= "  --out 路径          产物路径，默认 %TEMP%\AIProcess-Cost\latest.md`n`n"
    text .= "四条会读错的：`n"
    text .= "  - 期内和累计不能相减：累计含归不了日的旧单元，也可能落后于统计之后的轮次，两侧都可能偏。`n"
    text .= "  - 截断时合计仍按全部筛选行算，以体检行的行数为准。`n"
    text .= "  - 主题重名会返回候选，用 --path 指定。`n"
    text .= "  - 按天只有期内口径（历史累计摊不到某一天）。"
    return text
}
