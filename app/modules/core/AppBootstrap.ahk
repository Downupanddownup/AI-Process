#Requires AutoHotkey v2.0

; 单实例、启动参数、进程间通信

global AppMutexName := "AIProcess_SingleInstance_Mutex_7a3f9e2b"
global AppMutex := 0
global StartedFromContextMenu := false

EnsureSingleInstance() {
    global AppMutex
    AppMutex := DllCall("CreateMutex", "Ptr", 0, "Int", 1, "Str", AppMutexName, "Ptr")
    return DllCall("GetLastError") != 183
}

ActivateExistingInstance() {
    global MainGui
    if (MainGui) {
        ShowMainWindow()
    }
}

HasSetDirArg() {
    return A_Args.Length > 0 && A_Args[1] = "/setdir"
}

GetSetDirRequest() {
    if (A_Args.Length < 2 || Trim(A_Args[2]) = "") {
        throw Error("/setdir 后面缺少目录")
    }
    if (A_Args.Length != 2 && A_Args.Length != 4) {
        throw Error("用法：/setdir <目录> [/window 1|2|3]")
    }

    windowId := 1
    if (A_Args.Length = 4) {
        if (A_Args[3] != "/window" || !RegExMatch(A_Args[4], "^[123]$")) {
            throw Error("窗口参数必须是 /window 1、/window 2 或 /window 3")
        }
        windowId := A_Args[4] + 0
    }
    return Map("dirPath", A_Args[2], "windowId", windowId)
}

ApplySetDirRequest(request) {
    if (!DirExist(request["dirPath"])) {
        ShowFeedback("目录不存在：" request["dirPath"], true)
        return false
    }

    windowId := request["windowId"]
    if (windowId = 2 && !AppConfig["EnableWindow2"]) {
        ShowFeedback("窗口 2 未启用", true)
        return false
    }
    if (windowId = 3 && !AppConfig["EnableWindow3"]) {
        ShowFeedback("窗口 3 未启用", true)
        return false
    }

    SetActiveWindowId(windowId)
    SetCurrentDirAndOpenRequirement(request["dirPath"])
    RefreshMainWindow()
    return true
}

SendSetDirToExistingInstance(request) {
    tempFile := A_Temp "\AIProcess_SetDir.tmp"
    try {
        FileDelete(tempFile)
    } catch {
        ; 忽略
    }
    FileAppend(request["dirPath"] "`n" request["windowId"], tempFile, "UTF-8")

    DetectHiddenWindows(true)
    try {
        hwnd := 0
        for title in ["一窗", "二窗", "三窗"] {
            hwnd := WinExist(title)
            if (hwnd) {
                break
            }
        }
        if (!hwnd) {
            throw Error("找不到运行中的 AI Process")
        }
        SendMessage(0x4000, 0, 0, , "ahk_id " hwnd)
    } catch Error as err {
        ShowFeedback("设置目录失败：" err.Message, true)
    }
    DetectHiddenWindows(false)
}

OnSetDirMessage(wParam, lParam, msg, hwnd) {
    request := ReadSetDirTempFile()
    if (request["dirPath"] != "") {
        ApplySetDirRequest(request)
    }
    return 0
}

ReadSetDirTempFile() {
    tempFile := A_Temp "\AIProcess_SetDir.tmp"
    if (!FileExist(tempFile)) {
        return Map("dirPath", "", "windowId", 1)
    }
    content := FileRead(tempFile, "UTF-8")
    try {
        FileDelete(tempFile)
    } catch {
        ; 忽略
    }
    parts := StrSplit(content, "`n", "`r")
    return Map("dirPath", Trim(parts[1]), "windowId", parts.Length > 1 ? parts[2] + 0 : 1)
}
