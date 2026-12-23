#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

OnError(ErrHandler)
SetTimer(OnTimeout, -60000)

global AppRoot := RegExReplace(A_ScriptDir, "\\[^\\]+$", "")
global ConfigDir := AppRoot "\config"
global TemplateDir := AppRoot "\templates"
global ModulesDir := AppRoot "\modules"
global DataDir := AppRoot "\data"
global LibDir := AppRoot "\lib"
global gOutDir := A_Temp
global gLegacy := false
global gReportPath := ""
global gRenderedDir := ""
global gRenderedMarker := ""

#Include %A_ScriptDir%\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\modules\knowledge\definition\KnowledgeItem.ahk
#Include %A_ScriptDir%\..\modules\knowledge\definition\KnowledgeReference.ahk
#Include %A_ScriptDir%\..\modules\knowledge\repository\KnowledgeRepository.ahk
#Include %A_ScriptDir%\..\modules\knowledge\action\KnowledgeBodyCopy.ahk
#Include %A_ScriptDir%\..\modules\knowledge\action\KnowledgeReferenceCopy.ahk
#Include %A_ScriptDir%\..\modules\knowledge\query\KnowledgeQuery.ahk
#Include %A_ScriptDir%\..\modules\knowledge\service\KnowledgeReadService.ahk
#Include %A_ScriptDir%\..\modules\knowledge\maintenance\KnowledgeMaintenanceLog.ahk
#Include %A_ScriptDir%\..\modules\knowledge\usage\KnowledgeCopyLog.ahk
#Include %A_ScriptDir%\..\modules\knowledge\usage\KnowledgeCopyStats.ahk
#Include %A_ScriptDir%\..\modules\knowledge\validation\KnowledgeValidator.ahk
#Include %A_ScriptDir%\..\modules\knowledge\validation\KnowledgeSelfTest.ahk

for arg in A_Args {
    if (arg = "--legacy") {
        gLegacy := true
    } else if Trim(arg) != "" {
        gOutDir := Trim(arg)
    }
}
if !DirExist(gOutDir) {
    try {
        DirCreate(gOutDir)
    } catch {
        gOutDir := A_Temp
    }
}
gReportPath := gOutDir "\" (gLegacy ? "offlow-check.txt" : "knowledge-check.txt")
gRenderedDir := gOutDir "\" (gLegacy ? "offlow-prompts" : "knowledge-rendered")
gRenderedMarker := gLegacy ? ".offlow-prompts" : ".knowledge-rendered"

problems := []
try {
    problems := KnowledgeValidator.CheckAll()
    for problem in KnowledgeSelfTest.Run() {
        problems.Push(problem)
    }
} catch as e {
    Fail("自检脚本异常（第 " e.Line " 行）：" e.Message)
}

keys := []
refuse := PrepareRenderedDir(gRenderedDir)
if (refuse != "") {
    problems.Push(gRenderedDir " / " refuse)
} else {
    try {
        for dir in KnowledgeRepository.ListAllDirs() {
            SplitPath(dir, &key)
            keys.Push(key)
            try {
                body := KnowledgeRepository.RenderBody(key)
                if key = "sample" && !gLegacy {
                    rendered := KnowledgeRepository.RenderMaintenance(key)
                    samplePath := gRenderedDir "\sample.maintenance.txt"
                    if !WriteRaw(samplePath, rendered) || !(ReadRaw(samplePath) == rendered)
                        || InStr(rendered, "{{ref:") || !InStr(rendered, "sample_one\body.md")
                        problems.Push("sample / 维护渲染产物不完整")
                }
            } catch as e {
                problems.Push(key " / 渲染失败：" e.Message)
                continue
            }
            path := gRenderedDir "\" key ".txt"
            if !WriteRaw(path, body) {
                problems.Push(key " / 成品写不进去")
                continue
            }
            if (ReadRaw(path) != body) {
                problems.Push(key " / 成品与渲染不一致")
            }
        }
    } catch as e {
        Fail("自检脚本异常（第 " e.Line " 行）：" e.Message)
    }
}

text := (problems.Length = 0)
    ? "OK`n条数：" KnowledgeValidator.CountItems() "`n"
    : "失败 " problems.Length " 条`n"
for problem in problems {
    text .= problem "`n"
}
text .= "`n成品：" gRenderedDir "`n"
text .= "条目：" JoinKeys(keys) "`n"
WriteText(gReportPath, text)
ExitApp(problems.Length = 0 ? 0 : 2)

JoinKeys(keys) {
    text := ""
    for key in keys {
        text .= (text = "" ? "" : "、") key
    }
    return text = "" ? "（无）" : text
}

PrepareRenderedDir(dir) {
    global gRenderedMarker
    marker := dir "\" gRenderedMarker
    if !DirExist(dir) {
        try {
            DirCreate(dir)
        } catch {
            return "成品目录建不出来：" dir
        }
        try {
            file := FileOpen(marker, "w", "UTF-8-RAW")
            file.Write("knowledge rendered dir`n")
            file.Close()
        } catch {
            return "成品目录标记写不进去：" marker
        }
        return ""
    }
    if !FileExist(marker) {
        return "成品目录已存在且非本工具创建，未做清空"
    }
    Loop Files, dir "\*.txt", "F" {
        try FileDelete(A_LoopFileFullPath)
    }
    return ""
}

WriteRaw(path, text) {
    SplitPath(path, , &parentDir)
    if (parentDir != "" && !DirExist(parentDir)) {
        try {
            DirCreate(parentDir)
        } catch {
            return false
        }
    }
    try {
        file := FileOpen(path, "w", "UTF-8-RAW")
        file.Write(text)
        file.Close()
        return true
    } catch {
        return false
    }
}

ReadRaw(path) {
    try {
        file := FileOpen(path, "r", "UTF-8-RAW")
        text := file.Read()
        file.Close()
        return text
    } catch {
        return ""
    }
}

ErrHandler(error, mode) {
    Fail("脚本异常（第 " error.Line " 行）：" error.Message)
}

OnTimeout(*) {
    Fail("自检超时（60 秒），未产出文件。")
}

Fail(message) {
    global gReportPath, gOutDir, gLegacy
    if gReportPath = "" {
        gReportPath := gOutDir "\" (gLegacy ? "offlow-check.txt" : "knowledge-check.txt")
    }
    WriteText(gReportPath, message "`n")
    ExitApp(2)
}

WriteText(path, text) {
    try {
        file := FileOpen(path, "w", "UTF-8")
        file.Write(text)
        file.Close()
    } catch {
        try {
            file := FileOpen(A_Temp "\knowledge-check.txt", "w", "UTF-8")
            file.Write(text)
            file.Close()
        }
    }
}
