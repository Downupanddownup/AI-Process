#Requires AutoHotkey v2.0

global KnowledgeGui := ""
global KnowledgeSearchEdit := ""
global KnowledgeDomainCombo := ""
global KnowledgeKindCombo := ""
global KnowledgeClearButton := ""
global KnowledgeResultText := ""
global KnowledgeList := ""
global KnowledgeTitle := ""
global KnowledgePreviewButton := ""
global KnowledgePurposeLabel := ""
global KnowledgePurposeText := ""
global KnowledgePreview := ""
global KnowledgeReferenceLabel := ""
global KnowledgeReferenceList := ""
global KnowledgeStatsText := ""
global KnowledgeCopyBodyButton := ""
global KnowledgeCopyReferenceButton := ""
global KnowledgeCloseButton := ""
global KnowledgeStatus := ""
global KnowledgeSceneTab := ""
global KnowledgeScene := "usage"
global KnowledgeItems := []
global KnowledgeVisibleItems := []
global KnowledgeStats := Map()
global KnowledgeUpdateTimes := Map()
global KnowledgeMaintenanceStats := Map()
global KnowledgeStatsAvailable := true
global KnowledgeStatsError := ""
global KnowledgeMaintenanceStatsError := ""
global KnowledgeCurrentKey := ""
global KnowledgeCurrentName := ""
global KnowledgeReferencePaths := []
global KnowledgeReferenceHasBody := []
global KnowledgeFiltersReady := false

ShowKnowledgePanel(*) {
    global KnowledgeGui
    if GuiAlive(KnowledgeGui) {
        KnowledgeGui.Show()
        WinActivate("ahk_id " KnowledgeGui.Hwnd)
        KnowledgeGui.GetClientPos(, , &clientWidth, &clientHeight)
        OnKnowledgePanelSize(KnowledgeGui, 0, clientWidth, clientHeight)
        ReloadKnowledgeStats()
        RefreshKnowledgePanel()
        return
    }
    CreateKnowledgePanel()
}

ToggleKnowledgePanel(*) {
    global KnowledgeGui
    if GuiAlive(KnowledgeGui) {
        CloseKnowledgePanel()
    } else {
        ShowKnowledgePanel()
    }
}

CreateKnowledgePanel() {
    global KnowledgeTitle, KnowledgePreviewButton
    global KnowledgeGui, KnowledgeSearchEdit, KnowledgeDomainCombo, KnowledgeKindCombo
    global KnowledgeClearButton, KnowledgeResultText, KnowledgeList, KnowledgePurposeLabel
    global KnowledgePurposeText, KnowledgePreview, KnowledgeReferenceLabel, KnowledgeReferenceList
    global KnowledgeStatsText, KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton
    global KnowledgeCloseButton, KnowledgeStatus
    global KnowledgeSceneTab, KnowledgeScene

    KnowledgeScene := "usage"
    KnowledgeFiltersReady := false

    area := GetKnowledgeWorkArea()
    KnowledgeGui := Gui("+Resize +AlwaysOnTop", "个人知识库")
    dpiScale := DllCall("GetDpiForWindow", "ptr", KnowledgeGui.Hwnd, "uint") / 96
    if dpiScale <= 0 {
        dpiScale := 1
    }
    physicalWidth := Min(Floor(area["w"] * 0.92), Max(900, Floor(area["w"] * 0.80)))
    physicalHeight := Min(Floor(area["h"] * 0.92), Max(650, Floor(area["h"] * 0.80)))
    width := Round(physicalWidth / dpiScale)
    height := Round(physicalHeight / dpiScale)
    x := area["x"] + Floor((area["w"] - physicalWidth) / 2)
    y := area["y"] + Floor((area["h"] - physicalHeight) / 2)

    KnowledgeGui.Opt("+MinSize800x600")
    KnowledgeGui.BackColor := GetDialogBackColor()
    KnowledgeGui.MarginX := 12
    KnowledgeGui.MarginY := 12
    KnowledgeGui.SetFont("s9", "Microsoft YaHei UI")
    KnowledgeGui.OnEvent("Close", CloseKnowledgePanel)
    KnowledgeGui.OnEvent("Escape", CloseKnowledgePanel)
    KnowledgeGui.OnEvent("Size", OnKnowledgePanelSize)

    KnowledgeSearchEdit := KnowledgeGui.AddEdit("xm ym w300 h26", "")
    KnowledgeSearchEdit.OnEvent("Change", OnKnowledgeFilterChange)
    KnowledgeDomainCombo := KnowledgeGui.AddDropDownList("x+8 yp w160", ["全部"])
    KnowledgeDomainCombo.OnEvent("Change", OnKnowledgeFilterChange)
    KnowledgeKindCombo := KnowledgeGui.AddDropDownList("x+8 yp w160", ["全部"])
    KnowledgeKindCombo.OnEvent("Change", OnKnowledgeFilterChange)
    KnowledgeClearButton := KnowledgeGui.AddButton("x+8 yp w76 h26", "清除条件")
    KnowledgeClearButton.OnEvent("Click", ClearKnowledgeFilters)
    KnowledgeResultText := KnowledgeGui.AddText("xm y+10 w500 h20 cGray", "")

    KnowledgeList := KnowledgeGui.AddListView("xm y+8 w430 h420 -Multi", ["名称", "主归属", "性质", "近30天", "累计"])
    ApplyDialogListStyle(KnowledgeList)
    DisableListHeaderSort(KnowledgeList)
    KnowledgeList.OnEvent("ItemSelect", OnKnowledgeItemSelect)
    KnowledgeList.OnEvent("DoubleClick", OnKnowledgeItemDoubleClick)

    KnowledgeTitle := KnowledgeGui.AddEdit("x460 y72 w300 h24 +ReadOnly +Multi +Wrap -VScroll -Border -E0x200 -Tabstop", "")
    KnowledgeTitle.SetFont("s11 Bold")
    KnowledgePurposeLabel := KnowledgeGui.AddText("x460 y72 w300 h20 cGray", "用途（不随正文复制）")
    KnowledgePurposeText := KnowledgeGui.AddEdit("x460 y94 w300 h54 +ReadOnly +VScroll", "")
    KnowledgeSceneTab := KnowledgeGui.AddTab3("x460 y156 w300 h26", ["使用", "维护"])
    KnowledgeSceneTab.OnEvent("Change", OnKnowledgeSceneChange)
    ; 页签只负责选择场景，预览与公共控件均使用主窗口坐标。
    KnowledgeSceneTab.UseTab()
    KnowledgePreview := KnowledgeGui.AddEdit("x464 y186 w292 h226 +ReadOnly +VScroll", "")
    KnowledgeReferenceLabel := KnowledgeGui.AddText("x460 y404 w300 h20 cGray", "正文引用的细则（双击打开）")
    KnowledgeReferenceList := KnowledgeGui.AddListView("x460 y426 w300 h80 -Multi", ["名称", "用途"])
    ApplyDialogListStyle(KnowledgeReferenceList)
    DisableListHeaderSort(KnowledgeReferenceList)
    KnowledgeReferenceList.OnEvent("DoubleClick", OnKnowledgeReferenceDoubleClick)

    KnowledgeStatsText := KnowledgeGui.AddText("xm y+12 w400 h44 cGray", "")
    KnowledgeCopyBodyButton := KnowledgeGui.AddButton("xm y+34 w92 h28", "复制正文")
    KnowledgeCopyBodyButton.OnEvent("Click", CopyKnowledgeBody)
    KnowledgeCopyReferenceButton := KnowledgeGui.AddButton("x+8 yp w92 h28", "复制引用")
    KnowledgeCopyReferenceButton.OnEvent("Click", CopyKnowledgeReference)
    KnowledgePreviewButton := KnowledgeGui.AddButton("x+8 yp w92 h28 Disabled", "预览正文")
    KnowledgePreviewButton.OnEvent("Click", PreviewKnowledgeBody)
    KnowledgeCloseButton := KnowledgeGui.AddButton("x+8 yp w76 h28", "关闭")
    KnowledgeCloseButton.OnEvent("Click", CloseKnowledgePanel)
    KnowledgeStatus := KnowledgeGui.AddText("x+16 yp+5 w300 h20", "")

    ; 先移到最终位置，避免列表扩展时覆盖其他控件的旧位置并留下残影。
    LayoutKnowledgePanel(width, height)
    KnowledgeGui.Show("x" x " y" y " w" width " h" height)
    KnowledgeFiltersReady := true
    ReloadKnowledgeStats()
    RefreshKnowledgePanel()
}

OnKnowledgePanelSize(gui, minMax, width, height, *) {
    if minMax != -1 {
        LayoutKnowledgePanel(width, height)
    }
}

LayoutKnowledgePanel(width, height) {
    global KnowledgePreviewButton
    global KnowledgeGui, KnowledgeSearchEdit, KnowledgeDomainCombo, KnowledgeKindCombo
    global KnowledgeClearButton, KnowledgeResultText, KnowledgeList
    global KnowledgeReferenceLabel, KnowledgeReferenceList
    global KnowledgeStatsText, KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton
    global KnowledgeCloseButton, KnowledgeStatus
    global KnowledgeSceneTab
    if !GuiAlive(KnowledgeGui) {
        return
    }

    margin := 12
    searchWidth := Max(200, Floor(width * 0.30))
    comboWidth := Max(130, Floor(width * 0.15))
    KnowledgeSearchEdit.Move(margin, 12, searchWidth, 26)
    KnowledgeDomainCombo.Move(margin + searchWidth + 8, 12, comboWidth, 26)
    KnowledgeKindCombo.Move(margin + searchWidth + comboWidth + 16, 12, comboWidth, 26)
    KnowledgeClearButton.Move(margin + searchWidth + comboWidth * 2 + 24, 12, 76, 26)
    KnowledgeResultText.Move(margin, 46, width - 24, 20)

    contentY := 72
    bottomHeight := 96
    contentHeight := Max(220, height - contentY - bottomHeight - 12)
    leftWidth := Max(300, Floor((width - 36) * 0.44))
    rightX := margin + leftWidth + 12
    rightWidth := Max(260, width - rightX - margin)
    KnowledgeList.Move(margin, contentY, leftWidth, contentHeight)
    listColumnWidth := leftWidth - 24
    KnowledgeList.ModifyCol(1, Floor(listColumnWidth * 0.30))
    KnowledgeList.ModifyCol(2, Floor(listColumnWidth * 0.16))
    KnowledgeList.ModifyCol(3, Floor(listColumnWidth * 0.15))
    KnowledgeList.ModifyCol(4, Floor(listColumnWidth * 0.21))
    KnowledgeList.ModifyCol(5, Floor(listColumnWidth * 0.18))

    referenceLabelY := contentY + contentHeight - 22 - 76
    KnowledgeReferenceLabel.Move(rightX, referenceLabelY, rightWidth, 20)
    LayoutKnowledgePreview()
    KnowledgeReferenceList.Move(rightX, referenceLabelY + 22, rightWidth, 76)
    KnowledgeReferenceList.ModifyCol(1, Floor((rightWidth - 20) * 0.38))
    KnowledgeReferenceList.ModifyCol(2, Floor((rightWidth - 20) * 0.62))

    bottomY := height - 60
    KnowledgeStatsText.Move(margin, bottomY - 48, width - 24, 44)
    KnowledgeCopyBodyButton.Move(margin, bottomY, 92, 28)
    KnowledgeCopyReferenceButton.Move(margin + 100, bottomY, 92, 28)
    KnowledgePreviewButton.Move(margin + 200, bottomY, 92, 28)
    KnowledgeCloseButton.Move(width - 88, bottomY, 76, 28)
    KnowledgeStatus.Move(margin + 300, bottomY + 5, width - 420, 20)

    for ctrl in [KnowledgeReferenceLabel, KnowledgeSceneTab,
        KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton, KnowledgePreviewButton, KnowledgeCloseButton] {
        ctrl.Redraw()
    }
}

LayoutKnowledgePreview() {
    global KnowledgeList, KnowledgeTitle, KnowledgePurposeLabel, KnowledgePurposeText
    global KnowledgePreview, KnowledgeReferenceLabel, KnowledgeSceneTab
    KnowledgeList.GetPos(, &top)
    KnowledgeReferenceLabel.GetPos(&x, &refY, &w)
    ; 先确定宽度，再由编辑框按实际字体计算折行数。极长标题仍可在框内滚动。
    KnowledgeTitle.Move(x, top, w)
    lines := SendMessage(0xBA, 0, 0, KnowledgeTitle.Hwnd) ; EM_GETLINECOUNT
    purposeHeight := 84
    minPreviewHeight := 120
    maxTitleHeight := refY - top - 4 - purposeHeight - minPreviewHeight - 8
    titleHeight := Min(20 * lines + 4, Max(24, maxTitleHeight))
    KnowledgeTitle.Move(,,, titleHeight)
    purposeY := top + titleHeight + 4
    KnowledgePurposeLabel.Move(x, purposeY, w, 20)
    KnowledgePurposeText.Move(x, purposeY + 22, w, 54)
    previewY := purposeY + purposeHeight
    tabHeight := Max(minPreviewHeight, refY - previewY - 8)
    KnowledgeSceneTab.Move(x, previewY, w, 26)
    KnowledgePreview.Move(x, previewY + 26, w, tabHeight - 26)
    KnowledgeTitle.Redraw()
    KnowledgePurposeLabel.Redraw()
    KnowledgeSceneTab.Redraw()
}

RefreshKnowledgePanel() {
    global KnowledgeItems, KnowledgeUpdateTimes
    try {
        KnowledgeUpdateTimes := KnowledgeQuery.ContentUpdateTimes(KnowledgeMaintenanceLog.ReadEvents())
    } catch as e {
        KnowledgeUpdateTimes := Map()
        LogError("知识维护时间不可用，跳过更新时间排序：" e.Message)
    }
    try {
        KnowledgeItems := KnowledgeRepository.ListItems()
        RefreshKnowledgeFilterValues()
        ApplyKnowledgeFilters()
    } catch as e {
        ClearKnowledgeSelection("读取失败：" e.Message)
    }
}

RefreshKnowledgeFilterValues() {
    global KnowledgeItems, KnowledgeDomainCombo, KnowledgeKindCombo, KnowledgeFiltersReady
    previousDomain := KnowledgeDomainCombo.Text
    previousKind := KnowledgeKindCombo.Text
    values := KnowledgeQuery.ClassificationValues(KnowledgeItems)
    KnowledgeFiltersReady := false
    KnowledgeDomainCombo.Delete()
    KnowledgeDomainCombo.Add(["全部"])
    if values["domains"].Length > 0 {
        KnowledgeDomainCombo.Add(values["domains"])
    }
    KnowledgeKindCombo.Delete()
    KnowledgeKindCombo.Add(["全部"])
    if values["kinds"].Length > 0 {
        KnowledgeKindCombo.Add(values["kinds"])
    }
    SelectKnowledgeComboValue(KnowledgeDomainCombo, previousDomain)
    SelectKnowledgeComboValue(KnowledgeKindCombo, previousKind)
    KnowledgeFiltersReady := true
}

SelectKnowledgeComboValue(combo, value) {
    if value != "" {
        try {
            combo.Choose(value)
            return
        }
    }
    combo.Choose(1)
}

OnKnowledgeFilterChange(*) {
    global KnowledgeFiltersReady
    if KnowledgeFiltersReady {
        ApplyKnowledgeFilters()
    }
}

ClearKnowledgeFilters(*) {
    global KnowledgeSearchEdit, KnowledgeDomainCombo, KnowledgeKindCombo
    KnowledgeSearchEdit.Value := ""
    KnowledgeDomainCombo.Choose(1)
    KnowledgeKindCombo.Choose(1)
    ApplyKnowledgeFilters()
}

ApplyKnowledgeFilters() {
    global KnowledgeItems, KnowledgeVisibleItems, KnowledgeSearchEdit, KnowledgeDomainCombo
    global KnowledgeKindCombo, KnowledgeList, KnowledgeResultText, KnowledgeCurrentKey
    previousKey := KnowledgeCurrentKey
    KnowledgeVisibleItems := KnowledgeQuery.Filter(
        KnowledgeItems,
        KnowledgeSearchEdit.Value,
        KnowledgeDomainCombo.Text = "全部" ? "" : KnowledgeDomainCombo.Text,
        KnowledgeKindCombo.Text = "全部" ? "" : KnowledgeKindCombo.Text
    )
    KnowledgeQuery.SortForPanel(KnowledgeVisibleItems, KnowledgeStats, KnowledgeUpdateTimes)
    KnowledgeList.Delete()
    for item in KnowledgeVisibleItems {
        stats := KnowledgeCopyStats.ForKey(KnowledgeStats, item.Key)
        recent := KnowledgeStatsAvailable ? stats["copiesLast30Days"] : "—"
        total := KnowledgeStatsAvailable ? stats["totalCopies"] : "—"
        KnowledgeList.Add(, (item.HasMaintenance ? "【有维护】" : "") item.Name, item.Domain, item.Kind, recent, total)
    }
    RefreshKnowledgeResultText()
    if KnowledgeVisibleItems.Length = 0 {
        ClearKnowledgeSelection("没有匹配的知识")
        return
    }
    selectedRow := 1
    for index, item in KnowledgeVisibleItems {
        if item.Key = previousKey {
            selectedRow := index
            break
        }
    }
    KnowledgeList.Modify(selectedRow, "Select Focus")
    UpdateKnowledgePreview()
}

RefreshKnowledgeResultText() {
    KnowledgeResultText.Text := KnowledgeStatsAvailable
        ? "匹配 " KnowledgeVisibleItems.Length " 条（统计自复制日志启用后）"
        : "匹配 " KnowledgeVisibleItems.Length " 条（复制统计暂不可用）"
}

OnKnowledgeItemSelect(ctrl, row, selected) {
    if selected {
        UpdateKnowledgePreview()
    } else if !ctrl.GetNext(0) {
        ClearKnowledgeSelection("请选择知识")
    }
}

OnKnowledgeSceneChange(*) {
    global KnowledgeSceneTab, KnowledgeScene
    KnowledgeScene := (KnowledgeSceneTab.Value = 2) ? "maintenance" : "usage"
    UpdateKnowledgePreview()
}

OnKnowledgeItemDoubleClick(ctrl, row, *) {
    if row > 0 && row = ctrl.GetNext() && KnowledgeCopyBodyButton.Enabled {
        CopyKnowledgeBody()
    }
}

UpdateKnowledgePreview() {
    global KnowledgeTitle, KnowledgePreviewButton
    global KnowledgeList, KnowledgeVisibleItems, KnowledgeCurrentKey, KnowledgeCurrentName
    global KnowledgePurposeText, KnowledgePreview, KnowledgeScene
    global KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton
    row := KnowledgeList.GetNext(0)
    if row = 0 || row > KnowledgeVisibleItems.Length {
        ClearKnowledgeSelection("请选择知识")
        return
    }
    item := KnowledgeVisibleItems[row]
    try {
        usedReferences := []
        hasMaintenance := item.HasMaintenance
        if (KnowledgeScene = "maintenance" && !hasMaintenance) {
            previewBody := "该条目暂无维护内容"
        } else {
            rawBody := KnowledgeScene = "maintenance"
                ? KnowledgeRepository.ReadMaintenance(item.Key)
                : KnowledgeRepository.ReadBody(item.Key)
            previewBody := KnowledgeRepository.RenderText(item.Key, rawBody, usedReferences)
        }
        KnowledgeCurrentKey := item.Key
        KnowledgeCurrentName := item.Name
        KnowledgeTitle.Value := item.Name
        LayoutKnowledgePreview()
        KnowledgePurposeText.Value := item.Purpose
        KnowledgePreview.Value := previewBody
        RefreshKnowledgeReferences(usedReferences)
        RefreshKnowledgeSelectionStats(item.Key)
        actionsEnabled := KnowledgeScene = "usage" || hasMaintenance
        KnowledgeCopyBodyButton.Enabled := actionsEnabled
        KnowledgeCopyReferenceButton.Enabled := actionsEnabled
        KnowledgePreviewButton.Enabled := actionsEnabled
        KnowledgeStatus.Text := ""
    } catch as e {
        ClearKnowledgeSelection("预览失败：" e.Message)
    }
}

RefreshKnowledgeSelectionStats(key) {
    KnowledgeStatsText.Text := "使用复制：" KnowledgeStatsLine(KnowledgeStats, key, KnowledgeStatsError)
        . "`n维护复制：" KnowledgeStatsLine(KnowledgeMaintenanceStats, key, KnowledgeMaintenanceStatsError)
}

KnowledgeStatsLine(totals, key, failure) {
    if failure != ""
        return "统计不可用：" failure
    data := KnowledgeCopyStats.ForKey(totals, key)
    return "近30天 " data["copiesLast30Days"] "，累计 " data["totalCopies"]
        . "，最近 " (data["lastCopiedAt"] != "" ? data["lastCopiedAt"] : "记录期内无复制")
}

RefreshKnowledgeReferences(usedReferences) {
    global KnowledgeReferenceList, KnowledgeReferencePaths, KnowledgeReferenceHasBody
    KnowledgeReferenceList.Delete()
    KnowledgeReferencePaths := []
    KnowledgeReferenceHasBody := []
    for reference in usedReferences {
        KnowledgeReferencePaths.Push(reference.Path)
        KnowledgeReferenceHasBody.Push(reference.HasBody && FileExist(reference.Path))
        KnowledgeReferenceList.Add(, reference.Name != "" ? reference.Name : reference.Id, reference.Purpose)
    }
}

ClearKnowledgeSelection(message := "") {
    global KnowledgeTitle, KnowledgePreviewButton
    global KnowledgeCurrentKey, KnowledgeCurrentName
    global KnowledgePurposeText, KnowledgePreview, KnowledgeReferenceList
    global KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton, KnowledgeStatus, KnowledgeStatsText
    KnowledgeCurrentKey := ""
    KnowledgeCurrentName := ""
    KnowledgeTitle.Value := ""
    LayoutKnowledgePreview()
    KnowledgePreviewButton.Enabled := false
    KnowledgePurposeText.Value := ""
    KnowledgePreview.Value := message
    KnowledgeReferenceList.Delete()
    KnowledgeReferencePaths := []
    KnowledgeReferenceHasBody := []
    KnowledgeStatsText.Text := ""
    KnowledgeCopyBodyButton.Enabled := false
    KnowledgeCopyReferenceButton.Enabled := false
    KnowledgeStatus.Text := message
}

PreviewKnowledgeBody(*) {
    global AppRoot, KnowledgeCurrentKey, KnowledgeStatus, KnowledgeScene
    if KnowledgeCurrentKey = "" || !KnowledgePreviewButton.Enabled {
        return
    }
    try {
        path := KnowledgeBodyPreview.Create(AppRoot, KnowledgeCurrentKey, KnowledgeScene)
        KnowledgeStatus.Text := ""
        EditorOpener.Open(path)
    } catch as e {
        KnowledgeStatus.Text := (KnowledgeScene = "maintenance" ? "维护正文预览失败：" : "正文预览失败：") e.Message
    }
}

CopyKnowledgeBody(*) {
    global KnowledgeCurrentKey, KnowledgeCurrentName, KnowledgeScene
    if KnowledgeCurrentKey = "" || !KnowledgePreviewButton.Enabled {
        return
    }
    maintenance := KnowledgeScene = "maintenance"
    try {
        A_Clipboard := maintenance
            ? KnowledgeBodyCopy.BuildMaintenance(KnowledgeCurrentKey)
            : KnowledgeBodyCopy.Build(KnowledgeCurrentKey)
        logError := RecordKnowledgeCopy(KnowledgeCurrentKey, "copy_body", maintenance)
        label := maintenance ? "已复制维护正文：" : "已复制正文："
        KnowledgeStatus.Text := logError = ""
            ? label KnowledgeCurrentName
            : label KnowledgeCurrentName "；日志写入失败：" logError
    } catch as e {
        KnowledgeStatus.Text := (maintenance ? "维护正文复制失败：" : "正文复制失败：") e.Message
    }
}

CopyKnowledgeReference(*) {
    global KnowledgeCurrentKey, KnowledgeCurrentName, KnowledgeScene
    if KnowledgeCurrentKey = "" || !KnowledgePreviewButton.Enabled {
        return
    }
    maintenance := KnowledgeScene = "maintenance"
    try {
        A_Clipboard := KnowledgeReferenceCopy.Build(KnowledgeCurrentKey, KnowledgeScene)
        logError := RecordKnowledgeCopy(KnowledgeCurrentKey, "copy_reference", maintenance)
        label := maintenance ? "已复制维护引用：" : "已复制引用："
        KnowledgeStatus.Text := logError = ""
            ? label KnowledgeCurrentName
            : label KnowledgeCurrentName "；日志写入失败：" logError
    } catch as e {
        KnowledgeStatus.Text := (maintenance ? "维护引用复制失败：" : "引用复制失败：") e.Message
    }
}

RecordKnowledgeCopy(key, action, maintenance := false) {
    try {
        if maintenance {
            KnowledgeCopyLog.RecordMaintenance(key, action)
        } else {
            KnowledgeCopyLog.Record(key, action)
        }
    } catch as e {
        LogError("知识复制日志写入失败：" e.Message)
        return e.Message
    }
    ; 复制后刷新数字，下一次打开或筛选再排序，避免鼠标下的条目移位。
    ReloadKnowledgeStats()
    RefreshKnowledgeResultText()
    for row, item in KnowledgeVisibleItems {
        stats := KnowledgeCopyStats.ForKey(KnowledgeStats, item.Key)
        KnowledgeList.Modify(row, "Col4", KnowledgeStatsAvailable ? stats["copiesLast30Days"] : "—",
            KnowledgeStatsAvailable ? stats["totalCopies"] : "—")
    }
    RefreshKnowledgeSelectionStats(key)
    return ""
}

ReloadKnowledgeStats() {
    global KnowledgeStats, KnowledgeMaintenanceStats, KnowledgeStatsAvailable
    global KnowledgeStatsError, KnowledgeMaintenanceStatsError
    KnowledgeStats := LoadKnowledgeStats(false, &KnowledgeStatsError)
    KnowledgeMaintenanceStats := LoadKnowledgeStats(true, &KnowledgeMaintenanceStatsError)
    KnowledgeStatsAvailable := KnowledgeStatsError = ""
}

LoadKnowledgeStats(maintenance, &failure) {
    failure := ""
    try {
        events := maintenance ? KnowledgeCopyLog.ReadMaintenanceEvents() : KnowledgeCopyLog.ReadEvents()
        return KnowledgeCopyStats.Calculate(events)
    } catch as e {
        failure := e.Message
        return Map()
    }
}

OnKnowledgeReferenceDoubleClick(ctrl, row, *) {
    global KnowledgeReferencePaths, KnowledgeReferenceHasBody, KnowledgeStatus
    if row <= 0 || row > KnowledgeReferencePaths.Length {
        return
    }
    path := KnowledgeReferencePaths[row]
    if !KnowledgeReferenceHasBody[row] || !FileExist(path) {
        KnowledgeStatus.Text := "参考正文缺失：" path
        return
    }
    try {
        EditorOpener.Open(path)
    } catch as e {
        KnowledgeStatus.Text := "参考打开失败：" e.Message
    }
}

CloseKnowledgePanel(*) {
    global KnowledgeGui
    if GuiAlive(KnowledgeGui) {
        KnowledgeGui.Destroy()
    }
    KnowledgeGui := ""
    KnowledgeFiltersReady := false
    KnowledgeItems := []
    KnowledgeVisibleItems := []
    KnowledgeStats := Map()
    KnowledgeCurrentKey := ""
    KnowledgeCurrentName := ""
    KnowledgeReferencePaths := []
    KnowledgeReferenceHasBody := []
}

GetKnowledgeWorkArea() {
    try {
        WinGetPos(&windowX, &windowY, &windowWidth, &windowHeight, "A")
        area := KnowledgeWorkAreaAt(windowX + windowWidth / 2, windowY + windowHeight / 2)
        if area.Has("x") {
            return area
        }
    }
    MouseGetPos(&mouseX, &mouseY)
    area := KnowledgeWorkAreaAt(mouseX, mouseY)
    if area.Has("x") {
        return area
    }
    MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
    return Map("x", left, "y", top, "w", right - left, "h", bottom - top)
}

KnowledgeWorkAreaAt(x, y) {
    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &left, &top, &right, &bottom)
        if (x >= left && x < right && y >= top && y < bottom) {
            return Map("x", left, "y", top, "w", right - left, "h", bottom - top)
        }
    }
    return Map()
}
