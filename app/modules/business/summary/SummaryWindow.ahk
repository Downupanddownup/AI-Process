#Requires AutoHotkey v2.0

; SummaryWindow.ahk
; 经验总结窗口：基于 AHK 原生 Gui 实现

global SummaryGui := ""
global SummaryListView := ""
global SummaryTotalCountText := ""
global SummaryTotalText := ""
global SummaryRefreshButton := ""
global SummaryImportHistoryButton := ""
global SummaryFilterButtons := ""
global SummaryDateRangeText := ""
global SummaryCurrentFilter := "今天"
global SummaryCustomStartDate := ""
global SummaryCustomEndDate := ""
global SummaryCustomEndIsNow := true
global SummarySelectedThemePath := ""
global SummaryFilterAreaHeight := 0
global SummaryRowPathMap := Map()
global SummaryPathFilterEdit := ""
global SummaryPathFilterValue := ""

; 筛选选项
FILTER_DEFINITIONS := [
    {name: "今天"},
    {name: "本周"},
    {name: "上周"},
    {name: "本月"},
    {name: "上月"},
    {name: "本季"},
    {name: "本年"}
]

ShowSummaryWindow(*) {
    global SummaryGui

    if (SummaryGui) {
        SummaryGui.Show()
        WinActivate("经验总结")
        RefreshSummaryWindow()
        return
    }

    CreateSummaryGui()
    RefreshSummaryWindow()
}

CreateSummaryGui() {
    global SummaryGui, SummaryListView, SummaryTotalCountText, SummaryTotalText
    global SummaryRefreshButton, SummaryImportHistoryButton, SummaryFilterButtons, SummaryDateRangeText

    SummaryGui := Gui("+Resize +MinSize1290x600", "经验总结")
    SummaryGui.SetFont("s9", "Microsoft YaHei UI")
    SummaryGui.OnEvent("Close", SummaryGuiClose)
    SummaryGui.OnEvent("Size", SummaryGuiSize)

    ; 筛选条件区
    SummaryGui.Add("Text", "xm ym w80 h18", "筛选条件：")
    SummaryFilterButtons := []
    xPos := 80
    for filterDef in FILTER_DEFINITIONS {
        btn := SummaryGui.Add("Button", "x" xPos " ym w50 h22", filterDef.name)
        btn.OnEvent("Click", SummaryFilterButtonClick)
        SummaryFilterButtons.Push(btn)
        xPos += 54
    }

    xPos += 25 ; 固定按钮与自定义之间视觉分隔

    customBtn := SummaryGui.Add("Button", "x" xPos " ym w80 h22", "自定义")
    customBtn.OnEvent("Click", SummaryCustomFilterClick)
    SummaryFilterButtons.Push(customBtn)
    xPos += 78

    ; 在自定义按钮和日期范围之间增加空隙
    xPos += 30

    SummaryDateRangeText := SummaryGui.Add("Text", "x" xPos " ym w180 h22", "")
    xPos += 184

    SummaryImportHistoryButton := SummaryGui.Add("Button", "x" xPos " ym w80 h22", "导入历史主题")
    SummaryImportHistoryButton.OnEvent("Click", SummaryImportHistoryClick)
    xPos += 84

    SummaryRefreshButton := SummaryGui.Add("Button", "x" xPos " ym w50 h22", "刷新")
    SummaryRefreshButton.OnEvent("Click", SummaryRefreshClick)

    ; 路径筛选
    SummaryGui.Add("Text", "xm y+8 w60 h18", "路径筛选：")
    SummaryPathFilterEdit := SummaryGui.Add("Edit", "x+4 yp w180 h22")
    SummaryPathFilterEdit.OnEvent("Change", OnPathFilterChange)

    SummaryTotalCountText := SummaryGui.Add("Text", "x+12 yp w80 h18", "")

    ; ListView
    SummaryListView := SummaryGui.Add("ListView", "xm y+8 w1250 h380 Grid -Multi", ["序号", "主题名称", "归属项目", "最后访问时间", "目录状态", "总耗时(自身)", "人 / AI(自身)", "认知时长(自身)", "轮次(自身)", "人产出(自身)", "AI 产出(自身)"])
    SummaryListView.ModifyCol(1, "40 Integer Right")     ; 序号
    SummaryListView.ModifyCol(2, 180)                    ; 主题名称
    SummaryListView.ModifyCol(3, 200)                    ; 归属项目（容下最长仓库名）
    SummaryListView.ModifyCol(4, 140)                    ; 最后访问时间
    SummaryListView.ModifyCol(5, 70)                     ; 目录状态
    SummaryListView.ModifyCol(6, "90 Logical Right")     ; 总耗时(自身)，排序键为轮次总耗时（人+AI）
    SummaryListView.ModifyCol(7, "110 Logical Right")    ; 人 / AI(自身)，排序键为人时长
    SummaryListView.ModifyCol(8, "90 Logical Right")     ; 认知时长(自身)，排序键为认知时长（人思考 + ≤10min 间隔）
    SummaryListView.ModifyCol(9, "100 Logical")          ; 轮次(自身)，排序键为讨论轮数
    SummaryListView.ModifyCol(10, "90 Logical Right")    ; 人产出(自身)
    SummaryListView.ModifyCol(11, "90 Logical Right")    ; AI 产出(自身)
    SummaryListView.OnEvent("Click", SummaryListViewClick)
    SummaryListView.OnEvent("DoubleClick", SummaryListViewDoubleClick)
    SummaryListView.OnEvent("ItemSelect", SummaryListViewSelect)

    ; 合计行：当前筛选结果的"自身"口径合计，贴底部
    SummaryTotalText := SummaryGui.Add("Text", "xm y+8 w1250 h18", "")

    ; 计算窗口尺寸：固定 1290×700，主屏幕居中（列宽合计 1200 ≤ ListView 1250）
    width := 1290
    height := 700
    x := Integer((A_ScreenWidth - width) / 2)
    y := Integer((A_ScreenHeight - height) / 2)
    SummaryGui.Show(Format("w{} h{} x{} y{}", width, height, x, y))

    ; 默认选中“今天”
    UpdateFilterButtonState()
}

; ============================================================
; 窗口事件处理
; ============================================================

SummaryGuiClose(*) {
    global SummaryGui
    if (SummaryGui) {
        SummaryGui.Hide()
    }
}

SummaryGuiSize(gui, minMax, width, height) {
    global SummaryListView, SummaryTotalText

    if (minMax = -1 || !SummaryListView) {
        return
    }

    topReserved := 70     ; 筛选条件区高度 + 边距（两行）
    bottomReserved := 44   ; 底部边距 + 合计行
    minListHeight := 200

    newWidth := width - 40
    newHeight := height - topReserved - bottomReserved
    if (newHeight < minListHeight) {
        newHeight := minListHeight
    }

    SummaryListView.Move(10, topReserved, newWidth, newHeight)
    if (SummaryTotalText) {
        SummaryTotalText.Move(10, height - 38, newWidth, 18)
    }
}

; ============================================================
; 筛选条件处理
; ============================================================

SummaryFilterButtonClick(ctrl, *) {
    global SummaryCurrentFilter
    SummaryCurrentFilter := ctrl.Text
    UpdateFilterButtonState()
    RefreshSummaryWindow()
}

SummaryCustomFilterClick(*) {
    ShowCustomDateDialog()
}

SummaryRefreshClick(*) {
    RefreshSummaryWindow()
}

OnPathFilterChange(ctrl, *) {
    global SummaryPathFilterValue
    SummaryPathFilterValue := ctrl.Value
    RefreshSummaryWindow()
}

SummaryImportHistoryClick(*) {
    global AppRoot

    projectRoot := RegExReplace(AppRoot, "\\[^\\]+$")
    if (projectRoot = "") {
        projectRoot := AppRoot
    }

    defaultDir := projectRoot "\需求"
    if (!DirExist(defaultDir)) {
        defaultDir := projectRoot
    }

    ib := InputBox("选择要导入历史主题目录的根目录：", "导入历史主题", "w450 h130", defaultDir)
    if (ib.Result != "OK") {
        return
    }

    selectedDir := Trim(ib.Value)
    if (selectedDir = "" || !DirExist(selectedDir)) {
        MsgBox("目录无效", "AIProcess", "Iconx")
        return
    }

    count := ImportHistoricalThemes(selectedDir)
    MsgBox("已导入 " count " 个历史主题", "AIProcess", "Iconi")
    RefreshSummaryWindow()
}

UpdateFilterButtonState() {
    global SummaryFilterButtons, SummaryCurrentFilter
    for btn in SummaryFilterButtons {
        if (btn.Text = SummaryCurrentFilter || (SummaryCurrentFilter = "自定义" && btn.Text = "自定义")) {
            btn.Enabled := false
        } else {
            btn.Enabled := true
        }
    }
}

ShowCustomDateDialog() {
    global SummaryGui, SummaryCustomStartDate, SummaryCustomEndDate, SummaryCustomEndIsNow

    dialog := Gui("+Owner" SummaryGui.Hwnd " +ToolWindow", "自定义时间范围")
    dialog.SetFont("s9", "Microsoft YaHei UI")
    dialog.MarginX := 12
    dialog.MarginY := 10

    dialog.Add("Text", "xm ym", "开始日期：")
    startCtrl := dialog.Add("DateTime", "xm y+4 w140 vStartDate", "yyyy-MM-dd")

    dialog.Add("Text", "xm y+8", "结束日期：")
    endCtrl := dialog.Add("DateTime", "xm y+4 w140 vEndDate", "yyyy-MM-dd")
    nowCtrl := dialog.Add("CheckBox", "x+8 yp w60 vEndIsNow", "至今")

    ; 恢复上次选择
    try {
        if (SummaryCustomStartDate != "") {
            startCtrl.Value := SummaryCustomStartDate
        }
    }
    try {
        if (SummaryCustomEndDate != "") {
            endCtrl.Value := SummaryCustomEndDate
        }
    }
    nowCtrl.Value := SummaryCustomEndIsNow ? 1 : 0
    endCtrl.Enabled := !SummaryCustomEndIsNow

    nowCtrl.OnEvent("Click", (*) => endCtrl.Enabled := nowCtrl.Value != 1)

    okButton := dialog.Add("Button", "xm y+12 w70 h24 Default", "确定")
    okButton.OnEvent("Click", (*) => ApplyCustomDate(dialog, startCtrl, endCtrl, nowCtrl))

    cancelButton := dialog.Add("Button", "x+8 yp w70 h24", "取消")
    cancelButton.OnEvent("Click", (*) => dialog.Destroy())

    dialog.Show()
}

ApplyCustomDate(dialog, startCtrl, endCtrl, nowCtrl) {
    global SummaryCurrentFilter, SummaryCustomStartDate, SummaryCustomEndDate, SummaryCustomEndIsNow
    SummaryCurrentFilter := "自定义"
    SummaryCustomStartDate := startCtrl.Value
    SummaryCustomEndIsNow := nowCtrl.Value = 1
    if (!SummaryCustomEndIsNow) {
        SummaryCustomEndDate := endCtrl.Value
    }
    dialog.Destroy()
    UpdateFilterButtonState()
    RefreshSummaryWindow()
}

; ============================================================
; 数据加载与渲染
; ============================================================

RefreshSummaryWindow() {
    UpdateDateRangeText()
    RenderThemeList()
}

UpdateDateRangeText() {
    global SummaryDateRangeText, SummaryCurrentFilter
    global SummaryCustomStartDate, SummaryCustomEndDate, SummaryCustomEndIsNow

    dateRange := GetFilterDateRange(SummaryCurrentFilter, SummaryCustomStartDate, SummaryCustomEndDate, SummaryCustomEndIsNow)
    if (SummaryDateRangeText) {
        SummaryDateRangeText.Text := FormatDateRangeText(dateRange)
    }
}

FormatDateRangeText(dateRange) {
    startDate := dateRange["startDate"]
    endDate := dateRange["endDate"]
    if (startDate = "" && endDate = "") {
        return ""
    }
    if (startDate = endDate) {
        return startDate
    }
    return startDate " ~ " endDate
}

RenderThemeList() {
    global SummaryListView, SummaryTotalCountText, SummaryTotalText, SummaryCurrentFilter
    global SummaryCustomStartDate, SummaryCustomEndDate, SummaryCustomEndIsNow
    global SummaryRowPathMap, SummarySelectedThemePath

    SummaryListView.Delete()
    SummaryRowPathMap.Clear()

    dateRange := GetFilterDateRange(SummaryCurrentFilter, SummaryCustomStartDate, SummaryCustomEndDate, SummaryCustomEndIsNow)
    themes := LoadThemes(dateRange)

    filteredThemes := themes

    ; 应用路径筛选
    if (SummaryPathFilterValue != "") {
        pathFiltered := []
        for theme in filteredThemes {
            if (InStr(theme.path, SummaryPathFilterValue)) {
                pathFiltered.Push(theme)
            }
        }
        filteredThemes := pathFiltered
    }

    statsList := []
    for index, theme in filteredThemes {
        projectName := ExtractProjectName(theme.path)
        stats := LoadThemeStats(theme.path)   ; 每行一次：只读通过筛选的主题
        statsList.Push(stats)
        rowIndex := SummaryListView.Add(, index, theme.name, projectName, theme.lastAccessTime, theme.dirStatus
            , FormatStatDuration(stats, "roundTotalSec")
            , FormatStatHumanAi(stats)
            , FormatStatDuration(stats, "humanCognitionSec")
            , FormatStatRounds(stats)
            , FormatStatCount(stats, "humanChars")
            , FormatStatCount(stats, "aiChars"))
        SummaryRowPathMap[rowIndex] := theme.path
    }

    totalCount := filteredThemes.Length
    if (SummaryTotalCountText) {
        SummaryTotalCountText.Text := "共 " totalCount " 个主题"
    }

    if (SummaryTotalText) {
        SummaryTotalText.Text := (totalCount = 0)
            ? "合计（自身）：—"
            : FormatSummaryTotalLine(SumThemeStats(statsList))
    }

    SummarySelectedThemePath := ""
}

; 合计行文本：沿用本窗口列里的写法（X.X 时 / 讨N·执N·重N / N万字），保证合计能与上面各行对照。
; 天数段与"无统计"段都是条件显示：没有就不出现，不留 0 占位。
FormatSummaryTotalLine(totals) {
    text := "合计（自身 · 累计）：总耗时 " FormatStatDurationSec(totals["roundTotalSec"])
    daysText := FormatStatDurationDays(totals["roundTotalSec"])
    if (daysText != "") {
        text .= " ≈ " daysText "（自然日）"
    }
    workdaysText := FormatStatWorkdays(totals["roundTotalSec"])
    if (workdaysText != "") {
        text .= " · " workdaysText
    }
    text .= " · 人 " FormatStatDurationSec(totals["humanSec"])
    text .= " / AI " FormatStatDurationSec(totals["aiSec"])
    text .= " · 认知 " FormatStatDurationSec(totals["humanCognitionSec"])
    text .= " · 轮次 讨" totals["discussion"] "·执" totals["execute"]
    if (totals["rebuild"] > 0) {
        text .= "·重" totals["rebuild"]
    }
    text .= " · 人产出 " FormatStatCountValue(totals["humanChars"]) "字"
    text .= " / AI " FormatStatCountValue(totals["aiChars"]) "字"
    if (totals["noStats"] > 0) {
        text .= " · 其中 " totals["noStats"] " 个主题无统计"
    }
    return text
}


LoadThemes(dateRange) {
    global AppRoot

    projectRoot := RegExReplace(AppRoot, "\\[^\\]+$")
    if (projectRoot = "") {
        projectRoot := AppRoot
    }

    indexDir := projectRoot "\history\index"
    if (!DirExist(indexDir)) {
        return []
    }

    themeMap := Map()

    ; 获取需要读取的文件列表
    files := []
    Loop Files, indexDir "\*.jsonl", "F" {
        fileDate := SubStr(A_LoopFileName, 1, 10)
        if (IsDateInRange(fileDate, dateRange)) {
            files.Push(A_LoopFileFullPath)
        }
    }

    ; 读取每个文件
    for filePath in files {
        try {
            content := FileRead(filePath, "UTF-8")
            Loop Parse, content, "`n", "`r" {
                line := Trim(A_LoopField)
                if (line = "") {
                    continue
                }
                try {
                    record := JSON.Load(line)
                    path := record["path"]
                    time := record["time"]
                    themeDir := FindThemeDir(path)
                    if (themeDir = "") {
                        continue
                    }

                    if (!themeMap.Has(themeDir)) {
                        themeMap[themeDir] := time
                    } else if (time > themeMap[themeDir]) {
                        themeMap[themeDir] := time
                    }
                }
            }
        }
    }

    ; 转换为数组并排序
    themes := []
    for themeDir, lastTime in themeMap {
        SplitPath(themeDir, &themeName)
        exists := DirExist(themeDir)
        isArchived := IsArchivedTheme(themeDir)
        if (exists && isArchived) {
            dirStatus := "已归档"
        } else if (isArchived) {
            dirStatus := "已归档（目录缺失）"
        } else if (exists) {
            dirStatus := "存在"
        } else {
            dirStatus := "不存在"
        }

        themes.Push({
            path: themeDir,
            name: themeName,
            lastAccessTime: lastTime,
            dirStatus: dirStatus
        })
    }

    ; 按最后访问时间倒序
    SortThemesByTime(themes)

    return themes
}

FindThemeDir(path) {
    if (path = "" || !InStr(path, "\")) {
        return path
    }

    currentPath := path
    Loop 20 {
        if (DirExist(currentPath "\.aiprocess")) {
            return currentPath
        }
        parentPath := ""
        SplitPath(currentPath,, &parentPath)
        if (parentPath = "" || parentPath = currentPath) {
            break
        }
        currentPath := parentPath
    }

    return path
}

SortThemesByTime(themes) {
    ; 简单冒泡排序，把时间字符串转为纯数字后比较
    n := themes.Length
    Loop n - 1 {
        i := 1
        Loop n - A_Index {
            time1 := RegExReplace(themes[i].lastAccessTime, "[^\d]")
            time2 := RegExReplace(themes[i + 1].lastAccessTime, "[^\d]")
            if (time1 < time2) {
                tmp := themes[i]
                themes[i] := themes[i + 1]
                themes[i + 1] := tmp
            }
            i += 1
        }
    }
}

IsDateInRange(fileDate, dateRange) {
    if (dateRange["startDate"] = "" || dateRange["endDate"] = "") {
        return true
    }
    ; 统一转换为 yyyyMMdd 数字字符串后比较，避免 AHK 字符串比较报错
    fileDateNum := StrReplace(fileDate, "-")
    startNum := StrReplace(dateRange["startDate"], "-")
    endNum := StrReplace(dateRange["endDate"], "-")
    return fileDateNum >= startNum && fileDateNum <= endNum
}

GetFilterDateRange(filterName, customStart, customEnd, endIsNow) {
    now := A_Now
    today := FormatTime(now, "yyyy-MM-dd")

    startDate := ""
    endDate := ""

    switch filterName {
        case "今天":
            startDate := today
            endDate := today
        case "本周":
            startDate := GetWeekStart(now)
            endDate := today
        case "上周":
            weekStartTime := DateAdd(DateToTimestamp(GetWeekStart(now)), -7, "Days")
            lastWeekEnd := DateAdd(weekStartTime, 6, "Days")
            startDate := FormatTime(weekStartTime, "yyyy-MM-dd")
            endDate := FormatTime(lastWeekEnd, "yyyy-MM-dd")
        case "本月":
            startDate := SubStr(today, 1, 8) "01"
            endDate := today
        case "本季":
            todayNum := FormatTime(now, "yyyyMMdd")
            month := Integer(SubStr(todayNum, 5, 2))
            quarter := Ceil(month / 3)
            startMonth := (quarter - 1) * 3 + 1
            startDate := SubStr(todayNum, 1, 4) Format("{:02d}", startMonth) "01"
            endDate := today
        case "上月":
            thisMonthStart := SubStr(today, 1, 8) "01"
            lastMonthEndTime := DateAdd(DateToTimestamp(thisMonthStart), -1, "Days")
            lastMonthDay := Integer(FormatTime(lastMonthEndTime, "dd"))
            lastMonthStartTime := DateAdd(lastMonthEndTime, 1 - lastMonthDay, "Days")
            startDate := FormatTime(lastMonthStartTime, "yyyy-MM-dd")
            endDate := FormatTime(lastMonthEndTime, "yyyy-MM-dd")
        case "本年":
            startDate := SubStr(today, 1, 5) "01-01"
            endDate := today
        case "自定义":
            if (customStart != "") {
                startDate := FormatTime(customStart, "yyyy-MM-dd")
            }
            if (endIsNow) {
                endDate := today
            } else if (customEnd != "") {
                endDate := FormatTime(customEnd, "yyyy-MM-dd")
            }
    }

    return Map("startDate", startDate, "endDate", endDate)
}

DateToTimestamp(dateStr) {
    ; 将 yyyy-MM-dd 转换为 yyyyMMdd000000 时间戳
    return StrReplace(dateStr, "-") "000000"
}

GetWeekStart(nowTime) {
    ; 获取本周一，返回 yyyy-MM-dd
    formatted := FormatTime(nowTime, "yyyyMMdd")
    baseDate := "20000103"  ; 2000-01-03 是周一
    diff := DateDiff(formatted, baseDate, "Days")
    weekDayOffset := Mod(diff, 7)
    if (weekDayOffset < 0) {
        weekDayOffset += 7
    }
    monday := DateAdd(formatted, -weekDayOffset, "Days")
    return FormatTime(monday, "yyyy-MM-dd")
}

; ============================================================
; 列表选择事件与操作按钮
; ============================================================

SummaryListViewSelect(ctrl, item, selected) {
    global SummarySelectedThemePath
    if (selected && item > 0) {
        SummarySelectedThemePath := GetThemePathByRow(item)
    } else if (!selected) {
        SummarySelectedThemePath := ""
    }
}

SummaryListViewClick(ctrl, item) {
    global SummarySelectedThemePath
    if (item > 0) {
        SummarySelectedThemePath := GetThemePathByRow(item)
        themePath := GetThemePathByRow(item)
        ShowThemeDetailDialog(themePath)
    }
}

SummaryListViewDoubleClick(ctrl, item) {
    if (item > 0) {
        path := GetThemePathByRow(item)
        ShowThemeDetailDialog(path)
    }
}

GetThemePathByRow(rowIndex) {
    global SummaryRowPathMap
    if (SummaryRowPathMap.Has(rowIndex)) {
        return SummaryRowPathMap[rowIndex]
    }
    return ""
}

; ============================================================
; 主题详情弹窗
; ============================================================

ShowThemeDetailDialog(path) {
    global SummaryGui

    if (path = "") {
        return
    }

    SplitPath(path, &themeName)
    dirExists := DirExist(path)
    statsExists := FileExist(path "\.aiprocess\统计.md")
    reqExists := DomainConventions.HasRequirement(path)

    dialog := Gui("+Owner" SummaryGui.Hwnd " +ToolWindow", "主题详情")
    dialog.SetFont("s9", "Microsoft YaHei UI")
    dialog.MarginX := 12
    dialog.MarginY := 10

    dialog.Add("Text", "xm ym w80 h18", "名称：")
    dialog.Add("Text", "x+4 yp w400 h18", themeName)

    dialog.Add("Text", "xm y+8 w80 h18", "路径：")
    dialog.Add("Edit", "x+4 yp w400 h22 ReadOnly", path)

    dialog.Add("Text", "xm y+8 w80 h18", "目录状态：")
    dialog.Add("Text", "x+4 yp w100 h18", dirExists ? "存在" : "不存在")

    ; 操作按钮
    copyButton := dialog.Add("Button", "xm y+16 w80 h24", "复制路径")
    copyButton.OnEvent("Click", (*) => A_Clipboard := path)

    openDirButton := dialog.Add("Button", "x+8 yp w80 h24", "打开目录")
    openDirButton.OnEvent("Click", (*) => OpenThemeDir(path))
    openDirButton.Enabled := dirExists

    viewStatsButton := dialog.Add("Button", "x+8 yp w90 h24", "查看统计")
    viewStatsButton.OnEvent("Click", (*) => EditorOpener.Open(path "\.aiprocess\统计.md"))
    viewStatsButton.Enabled := statsExists

    viewReqButton := dialog.Add("Button", "x+8 yp w80 h24", "查看需求")
    viewReqButton.OnEvent("Click", (*) => EditorOpener.Open(DomainConventions.RequirementPath(path)))
    viewReqButton.Enabled := reqExists

    closeButton := dialog.Add("Button", "x+8 yp w80 h24 Default", "关闭")
    closeButton.OnEvent("Click", (*) => dialog.Destroy())

    dialog.Show()
}

OpenThemeDir(themePath) {
    if (themePath = "" || !DirExist(themePath)) {
        return
    }
    Run('explorer.exe "' themePath '"')
}

