#Requires AutoHotkey v2.0

RegisterGlobalHotkey() {
    global AppConfig

    try {
        Hotkey(AppConfig["Window1Hotkey"], ToggleWindow1)
    } catch Error as err {
        ownerHwnd := MainGui ? MainGui.Hwnd : 0
        MsgBox("1 号窗口热键注册失败：" AppConfig["Window1Hotkey"] "`n" err.Message, "AIProcess", "Iconx Owner" ownerHwnd)
    }

    if (AppConfig["EnableWindow2"]) {
        if (AppConfig["Window1Hotkey"] != AppConfig["Window2Hotkey"]) {
            try {
                Hotkey(AppConfig["Window2Hotkey"], ToggleWindow2)
            } catch Error as err {
                ownerHwnd := MainGui ? MainGui.Hwnd : 0
                MsgBox("2 号窗口热键注册失败：" AppConfig["Window2Hotkey"] "`n" err.Message, "AIProcess", "Iconx Owner" ownerHwnd)
            }
        }
    }

    if (AppConfig["EnableWindow3"]) {
        if (AppConfig["Window3Hotkey"] != AppConfig["Window1Hotkey"]
            && AppConfig["Window3Hotkey"] != AppConfig["Window2Hotkey"]) {
            try {
                Hotkey(AppConfig["Window3Hotkey"], ToggleWindow3)
            } catch Error as err {
                ownerHwnd := MainGui ? MainGui.Hwnd : 0
                MsgBox("3 号窗口热键注册失败：" AppConfig["Window3Hotkey"] "`n" err.Message, "AIProcess", "Iconx Owner" ownerHwnd)
            }
        }
    }

    RegisterKnowledgePanelHotkey()
}

RegisterKnowledgePanelHotkey() {
    global AppConfig, MainGui

    if !AppConfig["EnableKnowledgePanelHotkey"] {
        return
    }
    if (AppConfig["KnowledgePanelHotkey"] = AppConfig["Window1Hotkey"]
        || AppConfig["KnowledgePanelHotkey"] = AppConfig["Window2Hotkey"]
        || AppConfig["KnowledgePanelHotkey"] = AppConfig["Window3Hotkey"]) {
        return
    }

    try {
        Hotkey(AppConfig["KnowledgePanelHotkey"], ToggleKnowledgePanel)
    } catch Error as err {
        ownerHwnd := MainGui ? MainGui.Hwnd : 0
        MsgBox("个人知识库面板热键注册失败：" AppConfig["KnowledgePanelHotkey"] "`n" err.Message, "AIProcess", "Iconx Owner" ownerHwnd)
    }
}

ToggleWindow1(*) {
    ToggleWindow(1)
}

ToggleWindow2(*) {
    ToggleWindow(2)
}

ToggleWindow3(*) {
    ToggleWindow(3)
}
