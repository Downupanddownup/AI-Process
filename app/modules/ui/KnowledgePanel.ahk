#Requires AutoHotkey v2.0

global KnowledgeGui := ""
global KnowledgeSearchEdit := ""
global KnowledgeDomainCombo := ""
global KnowledgeKindCombo := ""
global KnowledgeClearButton := ""
global KnowledgeResultText := ""
global KnowledgeList := ""
global KnowledgeTitle := ""
global KnowledgeOpenButton := ""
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
global KnowledgeItems := []
global KnowledgeVisibleItems := []
global KnowledgeStats := Map()
global KnowledgeStatsAvailable := true
global KnowledgeStatsError := ""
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
    global KnowledgeTitle, KnowledgeOpenButton
    global KnowledgeGui, KnowledgeSearchEdit, KnowledgeDomainCombo, KnowledgeKindCombo
    global KnowledgeClearButton, KnowledgeResultText, KnowledgeList, KnowledgePurposeLabel
    global KnowledgePurposeText, KnowledgePreview, KnowledgeReferenceLabel, KnowledgeReferenceList
    global KnowledgeStatsText, KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton
    global KnowledgeCloseButton, KnowledgeStatus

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
    KnowledgePreview := KnowledgeGui.AddEdit("x460 y156 w300 h240 +ReadOnly +VScroll", "")
    KnowledgeReferenceLabel := KnowledgeGui.AddText("x460 y404 w300 h20 cGray", "参考文档（双击打开）")
    KnowledgeReferenceList := KnowledgeGui.AddListView("x460 y426 w300 h80 -Multi", ["名称", "用途"])
    ApplyDialogListStyle(KnowledgeReferenceList)
    DisableListHeaderSort(KnowledgeReferenceList)
    KnowledgeReferenceList.OnEvent("DoubleClick", OnKnowledgeReferenceDoubleClick)

    KnowledgeStatsText := KnowledgeGui.AddText("xm y+12 w400 h22 cGray", "")
    KnowledgeCopyBodyButton := KnowledgeGui.AddButton("xm y+34 w92 h28", "复制正文")
    KnowledgeCopyBodyButton.OnEvent("Click", CopyKnowledgeBody)
    KnowledgeCopyReferenceButton := KnowledgeGui.AddButton("x+8 yp w92 h28", "复制引用")
    KnowledgeCopyReferenceButton.OnEvent("Click", CopyKnowledgeReference)
    KnowledgeOpenButton := KnowledgeGui.AddButton("x+8 yp w92 h28 Disabled", "打开正文")
    KnowledgeOpenButton.OnEvent("Click", OpenKnowledgeBody)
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
    global KnowledgeOpenButton
    global KnowledgeGui, KnowledgeSearchEdit, KnowledgeDomainCombo, KnowledgeKindCombo
    global KnowledgeClearButton, KnowledgeResultText, KnowledgeList
    global KnowledgeReferenceLabel, KnowledgeReferenceList
    global KnowledgeStatsText, KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton
    global KnowledgeCloseButton, KnowledgeStatus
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
    bottomHeight := 70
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
    KnowledgeStatsText.Move(margin, bottomY - 24, leftWidth, 20)
    KnowledgeCopyBodyButton.Move(margin, bottomY, 92, 28)
    KnowledgeCopyReferenceButton.Move(margin + 100, bottomY, 92, 28)
    KnowledgeOpenButton.Move(margin + 200, bottomY, 92, 28)
    KnowledgeCloseButton.Move(width - 88, bottomY, 76, 28)
    KnowledgeStatus.Move(margin + 300, bottomY + 5, width - 420, 20)

    for ctrl in [KnowledgeReferenceLabel,
        KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton, KnowledgeOpenButton, KnowledgeCloseButton] {
        ctrl.Redraw()
    }
}

LayoutKnowledgePreview() {
    global KnowledgeList, KnowledgeTitle, KnowledgePurposeLabel, KnowledgePurposeText
    global KnowledgePreview, KnowledgeReferenceLabel
    KnowledgeList.GetPos(, &top)
    KnowledgeReferenceLabel.GetPos(&x, &refY, &w)
    ; 先确定宽度，再由编辑框按实际字体计算折行数。极长标题仍可在框内滚动。
    KnowledgeTitle.Move(x, top, w)
    lines := SendMessage(0xBA, 0, 0, KnowledgeTitle.Hwnd) ; EM_GETLINECOUNT
    purposeHeight := 84
    minPreviewHeight := 100
    maxTitleHeight := refY - top - 4 - purposeHeight - minPreviewHeight - 8
    titleHeight := Min(20 * lines + 4, Max(24, maxTitleHeight))
    KnowledgeTitle.Move(,,, titleHeight)
    purposeY := top + titleHeight + 4
    KnowledgePurposeLabel.Move(x, purposeY, w, 20)
    KnowledgePurposeText.Move(x, purposeY + 22, w, 54)
    previewY := purposeY + purposeHeight
    KnowledgePreview.Move(x, previewY, w, refY - previewY - 8)
    KnowledgeTitle.Redraw()
    KnowledgePurposeLabel.Redraw()
}

RefreshKnowledgePanel() {
    global KnowledgeItems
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
    KnowledgeList.Delete()
    for item in KnowledgeVisibleItems {
        stats := KnowledgeCopyStats.ForKey(KnowledgeStats, item.Key)
        recent := KnowledgeStatsAvailable ? stats["copiesLast30Days"] : "—"
        total := KnowledgeStatsAvailable ? stats["totalCopies"] : "—"
        KnowledgeList.Add(, item.Name, item.Domain, item.Kind, recent, total)
    }
    KnowledgeResultText.Text := KnowledgeStatsAvailable
        ? "匹配 " KnowledgeVisibleItems.Length " 条（统计自复制日志启用后）"
        : "匹配 " KnowledgeVisibleItems.Length " 条（复制统计暂不可用）"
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

OnKnowledgeItemSelect(ctrl, row, selected) {
    if selected {
        UpdateKnowledgePreview()
    } else if !ctrl.GetNext(0) {
        ClearKnowledgeSelection("请选择知识")
    }
}

OnKnowledgeItemDoubleClick(ctrl, row, *) {
    if row > 0 {
        CopyKnowledgeBody()
    }
}

UpdateKnowledgePreview() {
    global KnowledgeTitle, KnowledgeOpenButton
    global KnowledgeList, KnowledgeVisibleItems, KnowledgeCurrentKey, KnowledgeCurrentName
    global KnowledgePurposeText, KnowledgePreview
    row := KnowledgeList.GetNext(0)
    if row = 0 || row > KnowledgeVisibleItems.Length {
        ClearKnowledgeSelection("请选择知识")
        return
    }
    item := KnowledgeVisibleItems[row]
    try {
        previewBody := KnowledgeRepository.RenderBody(item.Key)
        KnowledgeCurrentKey := item.Key
        KnowledgeCurrentName := item.Name
        KnowledgeTitle.Value := item.Name
        LayoutKnowledgePreview()
        KnowledgePurposeText.Value := item.Purpose
        KnowledgePreview.Value := previewBody
        RefreshKnowledgeReferences(item.Key)
        RefreshKnowledgeSelectionStats(item.Key)
        KnowledgeCopyBodyButton.Enabled := true
        KnowledgeCopyReferenceButton.Enabled := true
        KnowledgeOpenButton.Enabled := true
        KnowledgeStatus.Text := ""
    } catch as e {
        ClearKnowledgeSelection("预览失败：" e.Message)
    }
}

RefreshKnowledgeSelectionStats(key) {
    global KnowledgeStatsText, KnowledgeStatsAvailable
    if !KnowledgeStatsAvailable {
        KnowledgeStatsText.Text := "复制统计不可用：" KnowledgeStatsError
        return
    }
    stats := KnowledgeCopyStats.ForKey(KnowledgeStats, key)
    last := stats["lastCopiedAt"] != "" ? stats["lastCopiedAt"] : "记录期内无复制"
    KnowledgeStatsText.Text := "最近复制：" last
}

RefreshKnowledgeReferences(key) {
    global KnowledgeReferenceList, KnowledgeReferencePaths, KnowledgeReferenceHasBody
    KnowledgeReferenceList.Delete()
    KnowledgeReferencePaths := []
    KnowledgeReferenceHasBody := []
    for reference in KnowledgeRepository.ListReferences(key) {
        KnowledgeReferencePaths.Push(reference.Path)
        KnowledgeReferenceHasBody.Push(reference.HasBody && FileExist(reference.Path))
        KnowledgeReferenceList.Add(, reference.Name != "" ? reference.Name : reference.Id, reference.Purpose)
    }
}

ClearKnowledgeSelection(message := "") {
    global KnowledgeTitle, KnowledgeOpenButton
    global KnowledgeCurrentKey, KnowledgeCurrentName
    global KnowledgePurposeText, KnowledgePreview, KnowledgeReferenceList
    global KnowledgeCopyBodyButton, KnowledgeCopyReferenceButton, KnowledgeStatus, KnowledgeStatsText
    KnowledgeCurrentKey := ""
    KnowledgeCurrentName := ""
    KnowledgeTitle.Value := ""
    LayoutKnowledgePreview()
    KnowledgeOpenButton.Enabled := false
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

OpenKnowledgeBody(*) {
    global KnowledgeCurrentKey, KnowledgeStatus
    if KnowledgeCurrentKey = "" {
        return
    }
    try {
        path := KnowledgeRepository.BodyPath(KnowledgeCurrentKey)
        if !FileExist(path) || DirExist(path) {
            KnowledgeStatus.Text := "正文文件缺失：" path
            return
        }
        KnowledgeStatus.Text := ""
        EditorOpener.Open(path)
    } catch as e {
        KnowledgeStatus.Text := "正文打开失败：" e.Message
    }
}

CopyKnowledgeBody(*) {
    global KnowledgeCurrentKey, KnowledgeCurrentName
    if KnowledgeCurrentKey = "" {
        return
    }
    try {
        A_Clipboard := KnowledgeBodyCopy.Build(KnowledgeCurrentKey)
        logError := RecordKnowledgeCopy(KnowledgeCurrentKey, "copy_body")
        KnowledgeStatus.Text := logError = ""
            ? "已复制正文：" KnowledgeCurrentName
            : "已复制正文；日志写入失败：" logError
    } catch as e {
        KnowledgeStatus.Text := "正文复制失败：" e.Message
    }
}

CopyKnowledgeReference(*) {
    global KnowledgeCurrentKey, KnowledgeCurrentName
    if KnowledgeCurrentKey = "" {
        return
    }
    try {
        A_Clipboard := KnowledgeReferenceCopy.Build(KnowledgeCurrentKey)
        logError := RecordKnowledgeCopy(KnowledgeCurrentKey, "copy_reference")
        KnowledgeStatus.Text := logError = ""
            ? "已复制引用：" KnowledgeCurrentName
            : "已复制引用；日志写入失败：" logError
    } catch as e {
        KnowledgeStatus.Text := "引用复制失败：" e.Message
    }
}

RecordKnowledgeCopy(key, action) {
    try {
        KnowledgeCopyLog.Record(key, action)
    } catch as e {
        LogError("知识复制日志写入失败：" e.Message)
        return e.Message
    }
    ReloadKnowledgeStats()
    ApplyKnowledgeFilters()
    return ""
}

ReloadKnowledgeStats() {
    global KnowledgeStats, KnowledgeStatsAvailable, KnowledgeStatsError
    try {
        KnowledgeStats := KnowledgeCopyStats.Calculate(KnowledgeCopyLog.ReadEvents())
        KnowledgeStatsAvailable := true
        KnowledgeStatsError := ""
    } catch as e {
        KnowledgeStats := Map()
        KnowledgeStatsAvailable := false
        KnowledgeStatsError := e.Message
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
