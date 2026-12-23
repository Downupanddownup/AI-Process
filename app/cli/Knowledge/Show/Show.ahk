#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

#Include %A_ScriptDir%\..\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\definition\KnowledgeItem.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\definition\KnowledgeReference.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\repository\KnowledgeRepository.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\action\KnowledgeReferenceCopy.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\query\KnowledgeQuery.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\usage\KnowledgeCopyLog.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\usage\KnowledgeCopyStats.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\service\KnowledgeReadService.ahk
#Include %A_ScriptDir%\..\_shared\KnowledgeCli.ahk

global OutPath := KnowledgeCli.OutPath("", "Show.md")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    key := "", out := "", scene := "usage"
    index := 1
    while index <= A_Args.Length {
        option := A_Args[index]
        if (option = "--help" || option = "-h") {
            KnowledgeCli.Finish(OutPath, KnowledgeCli.Header("读取知识正文") "用法：Show.bat <key> [--scene usage|maintenance] [--out 路径]`n")
        } else if option = "--out" {
            index++
            out := KnowledgeCli.RequireValue(A_Args, index, option)
        } else if option = "--scene" {
            index++
            scene := KnowledgeCli.RequireValue(A_Args, index, option)
        } else if SubStr(option, 1, 2) = "--" {
            throw Error("不认识的参数：" option)
        } else if key = "" {
            key := option
        } else {
            throw Error("只能指定一个知识 key")
        }
        index++
    }
    if key = "" {
        throw Error("缺少知识 key；用法：Show.bat <key> [--scene usage|maintenance] [--out 路径]")
    }
    OutPath := KnowledgeCli.OutPath(out, "Show.md")
    result := KnowledgeReadService.Show(key, scene)
    item := result["item"]
    text := KnowledgeCli.Header(item["name"] (scene = "maintenance" ? "（维护）" : ""))
    text .= "key：" item["key"] "`n`n"
    text .= "归属：" item["domain"] "；性质：" item["kind"] "；状态：" item["status"] "`n`n"
    text .= "用途：" item["purpose"] "`n`n"
    if (scene = "maintenance") {
        text .= "维护正文路径：" result["bodyPath"] "`n`n"
        text .= "使用正文路径：" result["usageBodyPath"] "`n`n"
        text .= "## 维护正文`n`n" result["body"] "`n`n"
    } else {
        text .= "正文路径：" result["bodyPath"] "`n`n"
        text .= "## 正文`n`n" result["body"] "`n`n"
    }
    text .= "## 参考文档`n`n"
    if result["references"].Length = 0 {
        text .= "无。`n"
    } else {
        text .= "| id | 名称 | 用途 | 路径 |`n|---|---|---|---|`n"
        for reference in result["references"] {
            text .= "| " KnowledgeCli.Escape(reference["id"]) " | " KnowledgeCli.Escape(reference["name"])
                . " | " KnowledgeCli.Escape(reference["purpose"]) " | " KnowledgeCli.Escape(reference["path"]) " |`n"
        }
    }
    KnowledgeCli.Finish(OutPath, text)
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
