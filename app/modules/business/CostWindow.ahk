#Requires AutoHotkey v2.0

; CostWindow.ahk
; 需求成本窗口：托盘入口「需求成本」→ 12 列排行；双击一行 → 检查器（左成本树，右指标 + 按天）。
; 纯展示：数据全部来自 ThemeCost（只读服务），本文件不算统计、不写任何文件。
; 口径见 约定.md 第一章（统计单元 / 根统计单元）；「自身」与「合计」的区别见 StatsSchema。
;
; 与经验总结窗口的分工：那边按"访问"、显示自身口径；这边按"需求"、显示含子主题。
; 两个窗口互不修改对方的取数与列。

global CostGui := ""
global CostListView := ""
global CostStatusText := ""
global CostTotalText := ""
global CostScopeNoteText := ""
global CostPathFilterEdit := ""
global CostPathFilterValue := ""
global CostRows := []
global CostVisibleRows := []
global CostSortKey := "lastActive"
global CostSortDesc := true

; 时间范围筛选：名称 / 自定义起止 / 是否至今
global CostTimeSel := TimeSelection()
global CostShiftButtons := []
global CostFilterButtons := []
global CostDateRangeText := ""
global CostFilterNames := ["全部", "今天", "本周", "本月", "本季", "本年", "自定义"]

global CostDetailGui := ""
global CostDetailTree := ""
global CostDetailSelectedText := ""
global CostDetailNodeByItem := Map()
global CostDetailCurrentNode := 0
global CostMetricRows := []          ; 12 行：{label, value, note}，固定骨架只换值
global CostDaysRows := []            ; 14 行：{date, bar, value}
global CostDaysEmptyText := ""
global CostDaysHeaderText := ""

; 右侧指标区：行位与标签（口径一律 aggregate；仅「自身」取 time）
global CostMetricSpec := [
    {label: "合计", y: 32},
    {label: "认知", y: 52},
    {label: "AI", y: 72},
    {label: "自身", y: 92},
    {label: "轮次", y: 136},
    {label: "轮间间隔", y: 180},
    {label: "剔除", y: 200},
    {label: "字数", y: 244},
    {label: "文件", y: 264},
    {label: "跨度", y: 308},
    {label: "Agent", y: 328},
    {label: "统计时间", y: 348}
]

global CostGroupSpec := [
    {title: "量", y: 12},
    {title: "结构", y: 116},
    {title: "时间", y: 160},
    {title: "产出", y: 224},
    {title: "活动", y: 288},
    {title: "按天（该节点及其子主题）", y: 378}
]

global CostColumns := [
    {title: "需求", width: 240, key: "name", numeric: false},
    {title: "项目", width: 150, key: "project", numeric: false},
    {title: "合计", width: 96, key: "totalSec", numeric: true},
    {title: "人（认知）", width: 88, key: "cognitionSec", numeric: true},
    {title: "AI", width: 84, key: "aiSec", numeric: true},
    {title: "轮次 合计·讨/执/建", width: 140, key: "rounds", numeric: true},
    {title: "字数 人/AI", width: 130, key: "humanChars", numeric: true},
    {title: "文件", width: 55, key: "files", numeric: true},
    {title: "子主题", width: 60, key: "children", numeric: true},
    {title: "跨度", width: 88, key: "spanDays", numeric: true},
    {title: "最后活动", width: 110, key: "lastActive", numeric: false},
    {title: "访问", width: 60, key: "visits", numeric: true}
]

; 期内口径的列集：删掉"子主题"（多数行期内为 0），"跨度"改成期内活跃天数
global CostColumnsPeriod := [
    {title: "需求", width: 240, key: "name", numeric: false},
    {title: "项目", width: 150, key: "project", numeric: false},
    {title: "合计(期内)", width: 96, key: "totalSec", numeric: true},
    {title: "人(认知·期内)", width: 96, key: "cognitionSec", numeric: true},
    {title: "AI(期内)", width: 90, key: "aiSec", numeric: true},
    {title: "轮次(期内)", width: 140, key: "rounds", numeric: true},
    {title: "字数(轮次口径)", width: 130, key: "humanChars", numeric: true},
    {title: "文件(期内)", width: 78, key: "files", numeric: true},
    {title: "天数(期内)", width: 88, key: "activeDays", numeric: true},
    {title: "最后活动(期内)", width: 120, key: "lastActive", numeric: false},
    {title: "访问(期内)", width: 78, key: "visits", numeric: true}
]

; 口径：累计 = 各行取全生命周期 aggregate；期内 = 各行取筛选区间内的轮次汇总
global CostCaliber := "累计"
global CostCaliberButtons := []
global CostActiveColumns := CostColumns
global CostListViewColumnCount := 12

; 统计口径说明：两套文案，随口径切换（同一句话在两种口径下都成立是不可能的）
global CostScopeNoteAll := "统计口径：合计 = 当前筛选涉及的顶级主题，各自历史累计（含子主题）之和，不随筛选区间重算。"
global CostScopeNotePeriod := "统计口径：合计 = 筛选区间内各轮次的认知+AI 之和（含子主题），按轮次发送日归期。"


ShowCostWindow(*) {
    global CostGui

    if (CostGui) {
        CostGui.Show()
        WinActivate("ahk_id " CostGui.Hwnd)
        RefreshCostRows()
        return
    }

    CreateCostGui()
    RefreshCostRows()
}


CreateCostGui() {
    global CostGui, CostListView, CostStatusText, CostTotalText, CostPathFilterEdit, CostColumns
    global CostFilterButtons, CostDateRangeText, CostScopeNoteText
    global CostCaliberButtons, CostActiveColumns, CostScopeNoteAll, CostShiftButtons

    CostGui := Gui("+Resize +MinSize1200x540", "需求成本")
    CostGui.SetFont("s9", "Microsoft YaHei UI")
    CostGui.OnEvent("Close", CostGuiClose)
    CostGui.OnEvent("Size", CostGuiSize)

    CostGui.Add("Text", "xm ym w62 h18", "路径筛选：")
    CostPathFilterEdit := CostGui.Add("Edit", "x+4 ym w240 h22")
    CostPathFilterEdit.OnEvent("Change", CostOnFilterChange)
    refreshButton := CostGui.Add("Button", "x+8 ym-1 w60 h24", "刷新")
    refreshButton.OnEvent("Click", CostRefreshClick)

    ; 口径开关：累计（全生命周期）/ 期内（筛选区间内）
    CostGui.Add("Text", "x+16 ym+3 w40 h18", "口径：")
    CostCaliberButtons := []
    for caliberName in ["累计", "期内"] {
        caliberButton := CostGui.Add("Button", "x+6 ym-1 w60 h24", caliberName)
        caliberButton.OnEvent("Click", CostOnCaliberClick)
        CostCaliberButtons.Push(caliberButton)
    }

    ; 第二行：时间范围
    CostFilterButtons := []
    xPos := 10
    for filterName in CostFilterNames {
        buttonWidth := (filterName = "自定义") ? 60 : 44
        filterButton := CostGui.Add("Button", "x" xPos " y36 w" buttonWidth " h22", filterName)
        filterButton.OnEvent("Click", CostOnFilterButtonClick)
        CostFilterButtons.Push(filterButton)
        xPos += buttonWidth + 4
    }
    ; 翻页：◀ ▶ 回到现在（单位跟随档位；「全部」「自定义」下置灰）
    prevButton := CostGui.Add("Button", "x+6 y36 w34 h22", "◀")
    prevButton.OnEvent("Click", CostOnPrevPeriod)
    nextButton := CostGui.Add("Button", "x+4 y36 w34 h22", "▶")
    nextButton.OnEvent("Click", CostOnNextPeriod)
    resetButton := CostGui.Add("Button", "x+4 y36 w84 h22", "回到现在")
    resetButton.OnEvent("Click", CostOnResetPeriod)
    CostShiftButtons := [prevButton, nextButton, resetButton]

    CostDateRangeText := CostGui.Add("Text", "x+10 y40 w420 h18", "")

    ; 统计口径说明：随口径切换（累计 / 期内 的合计含义不同）
    CostScopeNoteText := CostGui.Add("Text", "x900 y40 w560 h18", CostScopeNoteAll)

    titles := []
    for column in CostActiveColumns {
        titles.Push(column.title)
    }

    CostListView := CostGui.Add("ListView", "xm y72 w1470 h542 Grid -Multi", titles)
    index := 1
    for column in CostActiveColumns {
        CostListView.ModifyCol(index, column.width)
        index += 1
    }
    CostListView.OnEvent("ColClick", CostOnColClick)
    CostListView.OnEvent("DoubleClick", CostOnDoubleClick)

    CostStatusText := CostGui.Add("Text", "xm y+6 w1470 h18", "")
    CostTotalText := CostGui.Add("Text", "xm y+4 w1470 h18", "")

    width := 1500
    height := 718
    x := Integer((A_ScreenWidth - width) / 2)
    y := Integer((A_ScreenHeight - height) / 2)
    CostGui.Show(Format("w{} h{} x{} y{}", width, height, x, y))

    UpdateCostFilterButtonState()
    UpdateCostCaliberButtonState()
    UpdateCostDateRangeText()
}


UpdateCostFilterButtonState() {
    global CostFilterButtons, CostTimeSel

    for button in CostFilterButtons {
        ; 「自定义」是打开对话框的入口，不是档位：不置灰，否则自定义区间生效后再也打不开。
        if (button.Text = "自定义") {
            button.Enabled := true
            continue
        }
        button.Enabled := (button.Text != CostTimeSel.Preset())
    }
}


; ============================================================
; 口径：累计 / 期内
; ============================================================

CostOnCaliberClick(ctrl, *) {
    CostSetCaliber(ctrl.Text)
}


CostSetCaliber(caliber) {
    global CostCaliber

    if (caliber = CostCaliber) {
        return
    }
    CostCaliber := caliber
    CostSyncListViewColumns()
    UpdateCostCaliberButtonState()
    RenderCostList()
}


; 切换列集与列头：只差「子主题」一列（累计第 9 列），其余只改宽度与文字
CostSyncListViewColumns() {
    global CostListView, CostCaliber, CostActiveColumns, CostColumns, CostColumnsPeriod
    global CostListViewColumnCount, CostScopeNoteText, CostScopeNoteAll, CostScopeNotePeriod

    if (CostCaliber = "期内") {
        CostActiveColumns := CostColumnsPeriod
        if (CostListViewColumnCount = 12) {
            CostListView.DeleteCol(9)
            CostListViewColumnCount := 11
        }
    } else {
        CostActiveColumns := CostColumns
        if (CostListViewColumnCount = 11) {
            CostListView.InsertCol(9, "60", "子主题")
            CostListViewColumnCount := 12
        }
    }

    index := 1
    for column in CostActiveColumns {
        CostListView.ModifyCol(index, column.width, column.title)
        index += 1
    }

    if (CostScopeNoteText) {
        CostScopeNoteText.Text := (CostCaliber = "期内") ? CostScopeNotePeriod : CostScopeNoteAll
    }
}


UpdateCostCaliberButtonState() {
    global CostCaliberButtons, CostCaliber, CostTimeSel

    UpdateCostShiftButtonState()

    for button in CostCaliberButtons {
        if (button.Text = "期内") {
            ; "全部"档没有区间，期内等于全时段且会漏掉无轮次明细的单元，直接不给用
            button.Enabled := (CostTimeSel.Preset() != "全部") && (CostCaliber != "期内")
            continue
        }
        button.Enabled := (CostCaliber != "累计")
    }
}


UpdateCostDateRangeText() {
    global CostDateRangeText, CostTimeSel

    if (!CostDateRangeText) {
        return
    }
    if (CostTimeSel.Preset() = "全部") {
        CostDateRangeText.Text := ""
        return
    }
    range := CostTimeSel.Range()
    text := FormatDateRangeText(range)
    if (range["label"] != CostTimeSel.Preset()) {
        text .= "（" range["label"] "）"
    }
    CostDateRangeText.Text := text
}


; 翻页：偏移 ±1；可用性见 UpdateCostShiftButtonState
CostOnPrevPeriod(*) {
    global CostTimeSel
    CostTimeSel.ShiftBack()
    UpdateCostDateRangeText()
    UpdateCostShiftButtonState()
    RenderCostList()
}


CostOnNextPeriod(*) {
    global CostTimeSel
    CostTimeSel.ShiftForward()
    UpdateCostDateRangeText()
    UpdateCostShiftButtonState()
    RenderCostList()
}


; 回到"本单位本位"：上周→本周、上月→本月，偏移归零
CostOnResetPeriod(*) {
    global CostTimeSel
    CostTimeSel.Reset()
    UpdateCostFilterButtonState()
    UpdateCostDateRangeText()
    UpdateCostShiftButtonState()
    RenderCostList()
}


UpdateCostShiftButtonState() {
    global CostShiftButtons, CostTimeSel

    if (CostShiftButtons.Length < 3) {
        return
    }
    CostShiftButtons[1].Enabled := CostTimeSel.CanShiftBack(TimeRange.MinDay())
    CostShiftButtons[2].Enabled := CostTimeSel.CanShiftForward()
    CostShiftButtons[3].Enabled := (TimeRange.UnitOf(CostTimeSel.Preset()) != "")
}


CostOnFilterButtonClick(ctrl, *) {
    global CostTimeSel, CostCaliber

    name := ctrl.Text
    if (name = "自定义") {
        ShowCostCustomDateDialog()
        return
    }
    CostTimeSel.SelectPreset(name)
    if (name = "全部" && CostCaliber = "期内") {
        CostSetCaliber("累计")
    }
    UpdateCostFilterButtonState()
    UpdateCostCaliberButtonState()
    UpdateCostDateRangeText()
    RenderCostList()
}


ShowCostCustomDateDialog() {
    global CostGui, CostTimeSel

    dialog := Gui("+Owner" CostGui.Hwnd " +ToolWindow", "自定义时间范围")
    dialog.SetFont("s9", "Microsoft YaHei UI")
    dialog.MarginX := 12
    dialog.MarginY := 10

    dialog.Add("Text", "xm ym", "开始日期：")
    startCtrl := dialog.Add("DateTime", "xm y+4 w140", "yyyy-MM-dd")

    dialog.Add("Text", "xm y+8", "结束日期：")
    endCtrl := dialog.Add("DateTime", "xm y+4 w140", "yyyy-MM-dd")
    nowCtrl := dialog.Add("CheckBox", "x+8 yp w60", "至今")

    try {
        if (CostTimeSel.CustomStart != "") {
            startCtrl.Value := CostTimeSel.CustomStart
        }
    }
    try {
        if (CostTimeSel.CustomEnd != "") {
            endCtrl.Value := CostTimeSel.CustomEnd
        }
    }
    nowCtrl.Value := CostTimeSel.CustomEndIsNow ? 1 : 0
    endCtrl.Enabled := !CostTimeSel.CustomEndIsNow
    nowCtrl.OnEvent("Click", (*) => endCtrl.Enabled := nowCtrl.Value != 1)

    okButton := dialog.Add("Button", "xm y+12 w70 h24 Default", "确定")
    okButton.OnEvent("Click", (*) => ApplyCostCustomDate(dialog, startCtrl, endCtrl, nowCtrl))

    cancelButton := dialog.Add("Button", "x+8 yp w70 h24", "取消")
    cancelButton.OnEvent("Click", (*) => dialog.Destroy())

    dialog.Show()
}


ApplyCostCustomDate(dialog, startCtrl, endCtrl, nowCtrl) {
    global CostTimeSel

    endIsNow := nowCtrl.Value = 1
    endValue := endIsNow ? "" : endCtrl.Value
    CostTimeSel.SetCustomRange(startCtrl.Value, endValue, endIsNow)
    dialog.Destroy()
    UpdateCostFilterButtonState()
    UpdateCostDateRangeText()
    UpdateCostShiftButtonState()
    RenderCostList()
}


; 区间与「主题起止」有交集即保留（区间是日粒度，只比前 10 位）
CostRowInRange(row, dateRange) {
    startDate := dateRange["startDate"]
    endDate := dateRange["endDate"]
    if (startDate = "" || endDate = "") {
        return true
    }

    ; GetFilterDateRange 各分支返回的格式不统一（有的带横线、有的不带），统一成 yyyyMMdd 再比
    startNum := StrReplace(startDate, "-")
    endNum := StrReplace(endDate, "-")
    createdNum := StrReplace(SubStr(row["createdAt"], 1, 10), "-")
    activeNum := StrReplace(SubStr(row["lastActive"], 1, 10), "-")

    if (activeNum = "") {
        return false
    }
    if (createdNum = "") {
        return StrCompare(activeNum, startNum) >= 0
    }
    return StrCompare(createdNum, endNum) <= 0 && StrCompare(activeNum, startNum) >= 0
}


CostGuiClose(*) {
    global CostGui
    if (CostGui) {
        CostGui.Hide()
    }
}


CostGuiSize(gui, minMax, width, height) {
    global CostListView, CostStatusText, CostTotalText

    if (minMax = -1) {
        return
    }
    CostListView.Move(10, 72, width - 30, height - 142)
    CostStatusText.Move(10, height - 58, width - 30, 18)
    CostTotalText.Move(10, height - 38, width - 30, 18)
}


; ============================================================
; 列表
; ============================================================

RefreshCostRows(*) {
    global CostRows
    ThemePeriodCost.ClearCache()
    CostRows := ThemeCost.LoadRows()
    RenderCostList()
}


CostRefreshClick(*) {
    RefreshCostRows()
}


CostOnFilterChange(ctrl, *) {
    global CostPathFilterValue
    CostPathFilterValue := Trim(ctrl.Value)
    RenderCostList()
}


CostOnColClick(ctrl, col, *) {
    global CostActiveColumns, CostSortKey, CostSortDesc

    if (col < 1 || col > CostActiveColumns.Length) {
        return
    }
    column := CostActiveColumns[col]
    if (CostSortKey = column.key) {
        CostSortDesc := !CostSortDesc
    } else {
        CostSortKey := column.key
        CostSortDesc := column.numeric
    }
    RenderCostList()
}


CostOnDoubleClick(ctrl, row, *) {
    global CostVisibleRows

    if (row < 1 || row > CostVisibleRows.Length) {
        return
    }
    ShowCostDetail(CostVisibleRows[row])
}


RenderCostList() {
    global CostListView, CostStatusText, CostTotalText, CostRows, CostVisibleRows
    global CostPathFilterValue, CostSortKey, CostSortDesc, CostCaliber, CostActiveColumns
    global CostTimeSel

    dateRange := CostTimeSel.Range()
    startDay := SubStr(dateRange["startDate"], 1, 10)
    endDay := SubStr(dateRange["endDate"], 1, 10)

    ; 累计：按"主题起止与区间交叠"筛行；期内：行集由"区间内有没有轮次"决定，后者在汇总时才知道
    candidates := []
    for row in CostRows {
        if (CostPathFilterValue != "" && !InStr(row["path"], CostPathFilterValue)) {
            continue
        }
        if (CostCaliber = "累计" && !CostRowInRange(row, dateRange)) {
            continue
        }
        candidates.Push(row)
    }

    viewRows := []
    gapSec := 0
    gapUnits := 0
    mismatchRows := 0
    if (CostCaliber = "累计") {
        for row in candidates {
            viewRows.Push(row)
        }
    } else {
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
            ; 区间内没有任何轮次的主题不出现——这正是"这段时间在干什么"的答案
            if (totals["rounds"] = 0 && totals["totalSec"] <= 0) {
                continue
            }
            viewRows.Push(totals)
        }
    }

    ; 排序键可能属于被删掉的列（期内没有"子主题"）
    if (!CostSortKeyInColumns(CostSortKey)) {
        CostSortKey := "totalSec"
        CostSortDesc := true
    }

    CostVisibleRows := ThemeCost.SortRows(viewRows, CostSortKey, CostSortDesc)

    CostListView.Delete()
    for row in CostVisibleRows {
        cells := []
        for column in CostActiveColumns {
            cells.Push(FormatCostCell(row, column.key))
        }
        CostListView.Add("", cells*)
    }

    order := CostSortDesc ? "降序" : "升序"
    statusText := "共 " CostVisibleRows.Length " 个需求"
    if (CostTimeSel.Preset() != "全部") {
        rangeText := FormatDateRangeText(dateRange)
        statusText .= " · 筛选：" dateRange["label"] (rangeText != "" ? "（" rangeText "）" : "")
    }
    statusText .= " · 按「" CostColumnTitle(CostSortKey) "」" order
    if (CostCaliber = "期内") {
        statusText .= " · 口径：期内（按轮次发送日归期）"
        if (mismatchRows > 0) {
            statusText .= " · 文件数口径异常 " mismatchRows " 行"
        }
    } else {
        statusText .= " · 数据为各主题上次统计时间"
    }
    CostStatusText.Text := statusText

    if (CostTotalText) {
        totalLabel := (CostCaliber = "期内") ? "合计(期内)" : "合计"
        if (CostVisibleRows.Length = 0) {
            CostTotalText.Text := totalLabel " —"
        } else {
            totalLine := FormatCostTotalLine(ThemeCost.SumRows(CostVisibleRows), totalLabel, CostCaliber != "期内")
            if (CostCaliber = "期内" && gapUnits > 0) {
                totalLine .= " · 另有 " gapUnits " 个单元无轮次明细（" FormatCostDuration(gapSec) "）"
            }
            CostTotalText.Text := totalLine
        }
    }
}


; 一格的值：累计行与期内行的键同名，只有"文件"在期内要处理对账失败
FormatCostCell(row, key) {
    switch key {
        case "name":
            return row["name"]
        case "project":
            return row["project"]
        case "totalSec":
            return FormatCostDuration(row["totalSec"])
        case "cognitionSec":
            return FormatCostDuration(row["cognitionSec"])
        case "aiSec":
            return FormatCostDuration(row["aiSec"])
        case "rounds":
            return FormatCostRounds(row)
        case "humanChars":
            return FormatCostChars(row)
        case "files":
            if (row.Has("fileMismatch") && row["fileMismatch"]) {
                return "?"
            }
            return row["files"]
        case "children":
            return row["children"]
        case "activeDays":
            return row["activeDays"] " 天"
        case "spanDays":
            return FormatCostSpan(row["spanDays"])
        case "lastActive":
            return FormatCostActive(row["lastActive"])
        case "visits":
            return row["visits"]
    }
    return ""
}


CostSortKeyInColumns(key) {
    global CostActiveColumns
    for column in CostActiveColumns {
        if (column.key = key) {
            return true
        }
    }
    return false
}


CostColumnTitle(key) {
    global CostActiveColumns
    for column in CostActiveColumns {
        if (column.key = key) {
            return SubStr(column.title, 1, InStr(column.title, " ") ? InStr(column.title, " ") - 1 : StrLen(column.title))
        }
    }
    return key
}


; ============================================================
; 格式化
; ============================================================

FormatCostDuration(seconds) {
    totalMinutes := Floor(seconds / 60)
    if (totalMinutes <= 0) {
        return seconds > 0 ? "<1 分" : "0 分"
    }
    hours := Floor(totalMinutes / 60)
    minutes := Mod(totalMinutes, 60)
    if (hours = 0) {
        return minutes " 分"
    }
    if (minutes = 0) {
        return hours " 时"
    }
    return hours " 时 " minutes " 分"
}


FormatCostRounds(row) {
    if (row["rounds"] <= 0) {
        return "—"
    }
    return row["rounds"] " · " row["roundD"] "/" row["roundE"] "/" row["roundR"]
}


FormatCostChars(row) {
    return FormatStatCountValue(row["humanChars"]) " / " FormatStatCountValue(row["aiChars"])
}


FormatCostSpan(days) {
    if (days <= 0) {
        return "—"
    }
    if (days < 0.1) {
        return "<0.1 天"
    }
    return Format("{:.1f} 天", days)
}


FormatCostActive(text) {
    if (text = "") {
        return "—"
    }
    return SubStr(text, 6, 11)
}


; 合计行文本：键与行键同名，字数直接复用既有格式化函数；计数用共享的千分位函数。
; 轮次带 讨/执/建 标签，与列头「轮次 合计·讨/执/建」对应。
FormatCostTotalLine(totals, label := "合计", withChildren := true) {
    text := label " " FormatCostDuration(totals["totalSec"])
    daysText := FormatStatDurationDays(totals["totalSec"])
    if (daysText != "") {
        text .= " ≈ " daysText "（自然日）"
    }
    workdaysText := FormatStatWorkdays(totals["totalSec"])
    if (workdaysText != "") {
        text .= " · " workdaysText
    }
    text .= " · 认知 " FormatCostDuration(totals["cognitionSec"])
    text .= " / AI " FormatCostDuration(totals["aiSec"])
    text .= " · 轮次 "
    if (totals["rounds"] = 0) {
        text .= "—"
    } else {
        text .= AddStatThousandsSep(totals["rounds"])
        text .= "（讨 " AddStatThousandsSep(totals["roundD"])
        text .= " / 执 " AddStatThousandsSep(totals["roundE"])
        text .= " / 建 " AddStatThousandsSep(totals["roundR"]) "）"
    }
    text .= " · 字数 " FormatCostChars(totals)
    text .= " · 文件 " AddStatThousandsSep(totals["files"])
    if (withChildren) {
        text .= " · 子主题 " AddStatThousandsSep(totals["children"])
    }
    text .= " · 访问 " AddStatThousandsSep(totals["visits"])
    return text
}


; ============================================================
; 检查器弹窗
; ============================================================

ShowCostDetail(row) {
    global CostGui, CostDetailGui, CostDetailTree, CostDetailNodeByItem, CostDetailCurrentNode
    global CostDetailSelectedText, CostMetricRows, CostDaysRows, CostDaysEmptyText
    global CostMetricSpec, CostGroupSpec

    root := ThemeCost.BuildTree(row["path"])
    if (!IsObject(root)) {
        ShowFeedback("该需求没有可用的统计数据", true)
        return
    }

    if (CostDetailGui) {
        CostDetailGui.Destroy()
        CostDetailGui := ""
    }

    ownerOption := IsObject(CostGui) ? "+Owner" CostGui.Hwnd " " : ""
    CostDetailGui := Gui(ownerOption "+ToolWindow", row["name"] " — 成本（累计口径）")
    CostDetailGui.SetFont("s9", "Microsoft YaHei UI")
    CostDetailGui.OnEvent("Close", CostDetailClose)

    CostDetailTree := CostDetailGui.Add("TreeView", "xm ym w380 h620")
    CostDetailTree.OnEvent("Click", CostDetailTreeClick)

    ; 分组标题：灰、小一号、加粗
    CostDaysHeaderText := ""
    for group in CostGroupSpec {
        CostDetailGui.SetFont("s8 c808080 Bold", "Microsoft YaHei UI")
        headerCtrl := CostDetailGui.Add("Text", "x405 y" group.y " w660 h16", group.title)
        if (SubStr(group.title, 1, 2) = "按天") {
            CostDaysHeaderText := headerCtrl
        }
    }

    ; 指标行：标签灰常规 / 数值黑加粗 / 说明灰小字
    CostMetricRows := []
    for spec in CostMetricSpec {
        CostDetailGui.SetFont("s9 c606060", "Microsoft YaHei UI")
        labelCtrl := CostDetailGui.Add("Text", "x405 y" spec.y " w76 h18", spec.label)
        CostDetailGui.SetFont("s9 c000000 Bold", "Microsoft YaHei UI")
        valueCtrl := CostDetailGui.Add("Text", "x485 y" spec.y " w190 h18", "")
        CostDetailGui.SetFont("s8 c909090", "Microsoft YaHei UI")
        noteCtrl := CostDetailGui.Add("Text", "x680 y" spec.y " w380 h18", "")
        CostMetricRows.Push(Map("label", labelCtrl, "value", valueCtrl, "note", noteCtrl))
    }

    ; 按天：日期 / 条 / 数值，14 行固定骨架
    CostDaysRows := []
    Loop 14 {
        rowY := 398 + (A_Index - 1) * 15
        barY := rowY + 2
        CostDetailGui.SetFont("s8 c606060", "Microsoft YaHei UI")
        dateCtrl := CostDetailGui.Add("Text", "x405 y" rowY " w58 h14", "")
        barCtrl := CostDetailGui.Add("Text", "x466 y" barY " w2 h10 Background1F6FEB", "")
        CostDetailGui.SetFont("s8 c404040", "Microsoft YaHei UI")
        valueCtrl := CostDetailGui.Add("Text", "x740 y" rowY " w120 h14", "")
        dateCtrl.Visible := false
        barCtrl.Visible := false
        valueCtrl.Visible := false
        CostDaysRows.Push(Map("date", dateCtrl, "bar", barCtrl, "value", valueCtrl, "barX", 466, "barY", barY))
    }
    CostDetailGui.SetFont("s8 c909090", "Microsoft YaHei UI")
    CostDaysEmptyText := CostDetailGui.Add("Text", "x405 y398 w600 h16", "")
    CostDaysEmptyText.Visible := false

    CostDetailGui.SetFont("s9", "Microsoft YaHei UI")
    openButton := CostDetailGui.Add("Button", "x400 y630 w90 h26", "打开目录")
    openButton.OnEvent("Click", CostDetailOpenDir)
    copyButton := CostDetailGui.Add("Button", "x+8 yp w90 h26", "复制路径")
    copyButton.OnEvent("Click", CostDetailCopyPath)
    statsButton := CostDetailGui.Add("Button", "x+8 yp w110 h26", "打开统计文件")
    statsButton.OnEvent("Click", CostDetailOpenStats)
    CostDetailSelectedText := CostDetailGui.Add("Text", "x+16 yp+5 w330 h20", "")

    CostDetailNodeByItem := Map()

    rootItem := CostDetailTree.Add(FormatCostNodeText(root), 0)
    CostDetailNodeByItem[rootItem] := root
    firstLevelItems := []
    for child in root["children"] {
        firstLevelItems.Push(AddCostDetailNode(child, rootItem))
    }
    CostDetailTree.Modify(rootItem, "Expand")
    for item in firstLevelItems {
        CostDetailTree.Modify(item, "Expand")
    }

    CostDetailGui.Show("w1090 h680")
    CostShowDetailNode(root)
}


AddCostDetailNode(node, parentItem) {
    global CostDetailTree, CostDetailNodeByItem

    item := CostDetailTree.Add(FormatCostNodeText(node), parentItem)
    CostDetailNodeByItem[item] := node
    for child in node["children"] {
        AddCostDetailNode(child, item)
    }
    return item
}


FormatCostNodeText(node) {
    text := node["name"]
    total := node["total"]
    text .= "    " FormatCostDuration(total)

    if (node["isRework"]) {
        text .= "  ↻"
        return text
    }
    rework := node["reworkSec"]
    if (rework > 0) {
        percent := total > 0 ? Round(rework / total * 100) : 0
        text .= "  ↻" FormatCostDuration(rework) "(" percent "%)"
    }
    return text
}


CostDetailTreeClick(ctrl, item, *) {
    global CostDetailNodeByItem

    if (item && CostDetailNodeByItem.Has(item)) {
        CostShowDetailNode(CostDetailNodeByItem[item])
    }
}


CostShowDetailNode(node) {
    global CostDetailSelectedText, CostDetailCurrentNode

    CostDetailCurrentNode := node
    UpdateCostMetricRows(node)
    UpdateCostDaysRows(node)
    CostDetailSelectedText.Text := "当前选中：" node["name"]
}


SetCostMetric(index, valueText, noteText, visible := true) {
    global CostMetricRows

    row := CostMetricRows[index]
    row["label"].Visible := visible
    row["value"].Visible := visible
    row["note"].Visible := visible
    row["value"].Text := visible ? valueText : ""
    row["note"].Text := visible ? noteText : ""
}


UpdateCostMetricRows(node) {
    total := node["total"]
    cognition := node["cognitionSec"]
    human := node["humanSec"]
    ai := node["aiSec"]

    innerGap := cognition - human
    if (innerGap < 0) {
        innerGap := 0
    }

    SetCostMetric(1, FormatCostDuration(total), "= 认知 " FormatCostDuration(cognition) " + AI " FormatCostDuration(ai))
    SetCostMetric(2, FormatCostDuration(cognition), "= 思考 " FormatCostDuration(human) " + 阈值内间隔 " FormatCostDuration(innerGap))
    SetCostMetric(3, FormatCostDuration(ai), "")

    hasChildren := node["children"].Length > 0
    SetCostMetric(4, FormatCostDuration(node["self"]), "本目录，不含子主题", hasChildren)

    rounds := node["roundD"] + node["roundE"] + node["roundR"] + node["roundU"]
    SetCostMetric(5, rounds, "讨 " node["roundD"] " · 执 " node["roundE"] " · 建 " node["roundR"])

    SetCostMetric(6, FormatCostDuration(node["gapSec"]), "全部间隔，不计入合计")

    if (node["exclCount"] > 0) {
        SetCostMetric(7, "人 " FormatCostDuration(node["exclHumanSec"]) " / AI " FormatCostDuration(node["exclAiSec"]), node["exclCount"] " 次，不计入合计")
    } else {
        SetCostMetric(7, "—", "无剔除")
    }

    ratio := node["humanChars"] > 0 ? Format("{:.1f}", node["aiChars"] / node["humanChars"]) : "—"
    SetCostMetric(8, FormatStatCountValue(node["humanChars"]) " / " FormatStatCountValue(node["aiChars"]), "人 : AI = 1 : " ratio)
    SetCostMetric(9, node["humanFiles"] + node["aiFiles"], "人 " node["humanFiles"] " / AI " node["aiFiles"])

    SetCostMetric(10, FormatCostSpan(ThemeCost.SpanDays(node["createdAt"], node["lastActiveAt"])), FormatCostActive(node["createdAt"]) " → " FormatCostActive(node["lastActiveAt"]))

    agentNames := node["agents"]
    agentCount := agentNames = "" ? 0 : StrSplit(agentNames, " · ").Length
    SetCostMetric(11, (agentCount = 0 ? "—" : agentCount " 个"), TruncateCostText(agentNames, 40))
    SetCostMetric(12, FormatCostActive(node["computedAt"]), "各主题上次统计")
}


TruncateCostText(text, limit) {
    if (text = "" || StrLen(text) <= limit) {
        return text
    }
    return SubStr(text, 1, limit) "…"
}


UpdateCostDaysRows(node) {
    global CostDaysRows, CostDaysEmptyText, CostDaysHeaderText

    for row in CostDaysRows {
        row["date"].Visible := false
        row["bar"].Visible := false
        row["value"].Visible := false
    }
    CostDaysEmptyText.Visible := false

    days := node["days"]

    ; 按天合计与合计的差额：旧世代缺轮次明细时补不上，如实标出来
    daysSum := 0
    for dayKey, daySeconds in days {
        daysSum += daySeconds
    }
    headerText := "按天（该节点及其子主题）"
    if (node["total"] - daysSum > 60) {
        headerText .= "    ·    另有 " FormatCostDuration(node["total"] - daysSum) " 无轮次明细"
    }
    if (CostDaysHeaderText) {
        CostDaysHeaderText.Text := headerText
    }

    if (days.Count = 0) {
        CostDaysEmptyText.Text := "该节点没有轮次明细"
        CostDaysEmptyText.Visible := true
        return
    }

    keys := []
    for day in days {
        keys.Push(day)
    }
    SortCostDayKeys(keys)

    ; 画得下就全画；画不下（超过 13 天）就把最早的那些折成一行
    totalDays := keys.Length
    dailyLimit := 13
    olderDays := 0
    olderSeconds := 0
    startIndex := 1
    if (totalDays > dailyLimit) {
        olderDays := totalDays - dailyLimit
        Loop olderDays {
            olderSeconds += days[keys[A_Index]]
        }
        startIndex := olderDays + 1
    }

    maxSeconds := 0
    index := 0
    for day in keys {
        index += 1
        if (index < startIndex) {
            continue
        }
        if (days[day] > maxSeconds) {
            maxSeconds := days[day]
        }
    }

    rowIndex := 1
    if (olderDays > 0) {
        olderRow := CostDaysRows[1]
        olderRow["date"].Text := "更早 " olderDays " 天"
        olderRow["date"].Visible := true
        olderRow["bar"].Visible := false
        olderRow["value"].Text := FormatCostDuration(olderSeconds)
        olderRow["value"].Visible := true
        rowIndex := 2
    }

    index := 0
    for day in keys {
        index += 1
        if (index < startIndex) {
            continue
        }
        seconds := days[day]
        barWidth := maxSeconds > 0 ? Round(seconds / maxSeconds * 256) : 0
        if (barWidth < 2) {
            barWidth := 2
        }
        row := CostDaysRows[rowIndex]
        row["date"].Text := SubStr(day, 6, 5)
        row["date"].Visible := true
        row["bar"].Move(row["barX"], row["barY"], barWidth, 10)
        row["bar"].Visible := true
        row["value"].Text := FormatCostDuration(seconds)
        row["value"].Visible := true
        rowIndex += 1
    }
}


SortCostDayKeys(keys) {
    count := keys.Length
    if (count < 2) {
        return
    }
    Loop count - 1 {
        position := A_Index + 1
        item := keys[position]
        cursor := position - 1
        while (cursor >= 1 && StrCompare(keys[cursor], item) > 0) {
            keys[cursor + 1] := keys[cursor]
            cursor -= 1
        }
        keys[cursor + 1] := item
    }
}


CostDetailClose(*) {
    global CostDetailGui, CostDetailTree, CostDetailNodeByItem, CostDetailCurrentNode
    global CostMetricRows, CostDaysRows, CostDaysEmptyText

    if (CostDetailGui) {
        CostDetailGui.Destroy()
        CostDetailGui := ""
    }
    CostDetailTree := ""
    CostDetailNodeByItem := Map()
    CostDetailCurrentNode := 0
    CostMetricRows := []
    CostDaysRows := []
    CostDaysEmptyText := ""
}


; ============================================================
; 底部三键：作用于当前选中节点
; ============================================================

CostDetailOpenDir(*) {
    global CostDetailCurrentNode

    if (!IsObject(CostDetailCurrentNode)) {
        return
    }
    OpenThemeDir(CostDetailCurrentNode["path"])
}


CostDetailCopyPath(*) {
    global CostDetailCurrentNode

    if (!IsObject(CostDetailCurrentNode)) {
        return
    }
    A_Clipboard := CostDetailCurrentNode["path"]
}


CostDetailOpenStats(*) {
    global CostDetailCurrentNode

    if (!IsObject(CostDetailCurrentNode)) {
        return
    }
    statsFile := CostDetailCurrentNode["path"] "\.aiprocess\统计.md"
    if (!FileExist(statsFile)) {
        ShowFeedback("该节点还没有统计文件", true)
        return
    }
    EditorOpener.Open(statsFile)
}
