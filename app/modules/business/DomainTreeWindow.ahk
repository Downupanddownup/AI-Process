#Requires AutoHotkey v2.0

; 需求树窗口：把递归的对话域结构铺成一棵可点的树，双击 = 「设目录」的快捷操作
; 全程只读目录结构；唯一的写动作是双击后切当前目录（不碰文件、不建 需求.txt）

global DomainTreeWindow := ""
global DomainTreeView := ""
global DomainTreeNodeByItem := Map()      ; itemId → Map("path", …, "isGroup", …)
global DomainTreeCurrentItem := 0         ; 建树时记下"当前目录"那个节点；0 = 不在树里


ShowDomainTreeWindow(*) {
    rootDir := DomainTree.FindRoot(GetCurrentDir())
    if (rootDir = "") {
        ShowFeedback("当前目录不在任何对话域内", true)
        return
    }

    ; 重开 = 销毁重建：避开 TreeView 没有 DeleteAll，也顺带清掉上一次的展开与选中态
    CloseDomainTreeWindow()
    CreateDomainTreeWindow()
    BuildDomainTree(rootDir)
    ShowDomainTreeWindowAtCenter()
}


CreateDomainTreeWindow() {
    global DomainTreeWindow, DomainTreeView, MainGui

    ownerHwnd := MainGui ? MainGui.Hwnd : 0
    guiOptions := ""
    if (ownerHwnd) {
        guiOptions .= "+Owner" ownerHwnd
    }

    DomainTreeWindow := Gui(guiOptions, "需求树")
    DomainTreeWindow.BackColor := "F7F7F7"
    DomainTreeWindow.MarginX := 10
    DomainTreeWindow.MarginY := 10
    DomainTreeWindow.SetFont("s8", "Microsoft YaHei UI")
    DomainTreeWindow.OnEvent("Close", CloseDomainTreeWindow)
    DomainTreeWindow.OnEvent("Escape", CloseDomainTreeWindow)

    ; +/− 保留（口径是「全展开、可收起」）：初始展开仍由建树时统一 Expand 决定，
    ; 收起交给控件自己，不再挂 ItemExpand 把它展回去
    DomainTreeView := DomainTreeWindow.AddTreeView("xm ym w340 h460")
    ; 单击 = 只选中 → 不挂 ItemSelect，控件的默认行为就是我们要的
    DomainTreeView.OnEvent("DoubleClick", OnDomainTreeDoubleClick)
}


BuildDomainTree(rootDir) {
    global DomainTreeView

    rootItem := DomainTreeView.Add(DomainTree.LabelFor(rootDir), 0)
    RegisterDomainTreeNode(rootItem, rootDir, false)

    for node in DomainTree.ListChildNodes(rootDir) {
        AddDomainTreeNode(node, rootItem)
    }

    DomainTreeView.Modify(rootItem, "Expand")
}


AddDomainTreeNode(node, parentItem) {
    global DomainTreeView

    itemId := DomainTreeView.Add(node["label"], parentItem)
    RegisterDomainTreeNode(itemId, node["path"], node["isGroup"])

    for child in node["children"] {
        AddDomainTreeNode(child, itemId)
    }
    DomainTreeView.Modify(itemId, "Expand")
}


; 节点登记：只存双击要用的两个事实，顺带在建树时就认出"当前目录"那个节点
; （省掉一张 path→item 的映射表；路径比较复用既有的 PathsEqual）
RegisterDomainTreeNode(itemId, dirPath, isGroup) {
    global DomainTreeNodeByItem, DomainTreeCurrentItem

    DomainTreeNodeByItem[itemId] := Map("path", dirPath, "isGroup", isGroup)
    if (PathsEqual(dirPath, GetCurrentDir())) {
        DomainTreeCurrentItem := itemId
    }
}


; 先建完再 Show：建树期间的 Modify/Add 不会回抛事件，也不会闪
ShowDomainTreeWindowAtCenter() {
    global DomainTreeWindow, MainGui

    width := 360
    height := 480
    if (MainGui) {
        WinGetPos(&mainX, &mainY, &mainW, &mainH, "ahk_id " MainGui.Hwnd)
        x := mainX + Floor((mainW - width) / 2)
        y := mainY + Floor((mainH - height) / 2)
        DomainTreeWindow.Show("w" width " h" height " x" x " y" y)
    } else {
        DomainTreeWindow.Show("w" width " h" height)
    }
    LocateCurrentDirInTree()
}


; 打开时定位：当前目录若在树里有节点 → 选中并滚入视野；
; 不在（如 基础信息、仓库根、已被删除的目录）→ 不选任何节点
LocateCurrentDirInTree() {
    global DomainTreeView, DomainTreeCurrentItem

    if (DomainTreeCurrentItem = 0) {
        return
    }
    DomainTreeView.Modify(DomainTreeCurrentItem, "Select")
    DomainTreeView.Modify(DomainTreeCurrentItem, "Vis")
}


OnDomainTreeDoubleClick(ctrl, *) {
    global DomainTreeNodeByItem

    ; 双击落在 +/− 上是展开/收起，不是"设目录"——否则点一下收起按钮就会把树关掉
    if (IsDomainTreeExpandButtonClick(ctrl)) {
        return
    }

    ; 不依赖回调参数签名：双击必然先完成选中，用 GetSelection() 取节点最稳
    itemId := ctrl.GetSelection()
    if (itemId = 0 || !DomainTreeNodeByItem.Has(itemId)) {
        return
    }

    node := DomainTreeNodeByItem[itemId]
    if (node["isGroup"]) {
        return      ; 分组节点是容器不是对话域，双击无动作
    }

    SetCurrentDirAndRefresh(node["path"], "需求树")
    CloseDomainTreeWindow()
}


; 双击点是否落在节点前的 +/− 上。
; 若 +/− 上的双击也会触发 DoubleClick，表现就是"收起一下、树被关掉"——这里先做命中测试：
; TVM_HITTEST(0x1111) 的 TVHITTESTINFO{pt, flags, hItem}，flags 在偏移 8，
; TVHT_ONITEMBUTTON = 0x0010（实测 +/− 区 0x0010、标签区 0x0004、缩进区 0x0008）。
IsDomainTreeExpandButtonClick(ctrl) {
    pt := Buffer(8, 0)
    if (!DllCall("GetCursorPos", "Ptr", pt)) {
        return false
    }
    DllCall("ScreenToClient", "Ptr", ctrl.Hwnd, "Ptr", pt)

    hti := Buffer(24, 0)
    NumPut("Int", NumGet(pt, 0, "Int"), hti, 0)
    NumPut("Int", NumGet(pt, 4, "Int"), hti, 4)
    SendMessage(0x1111, 0, hti.Ptr, ctrl)
    return (NumGet(hti, 8, "UInt") & 0x0010) ? true : false
}


CloseDomainTreeWindow(*) {
    global DomainTreeWindow, DomainTreeView, DomainTreeNodeByItem, DomainTreeCurrentItem

    if (DomainTreeWindow) {
        DomainTreeWindow.Destroy()
        DomainTreeWindow := ""
    }
    DomainTreeView := ""
    DomainTreeNodeByItem := Map()
    DomainTreeCurrentItem := 0
}
