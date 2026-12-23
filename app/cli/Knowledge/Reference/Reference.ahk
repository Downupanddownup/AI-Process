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

global OutPath := KnowledgeCli.OutPath("", "Reference.txt")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    key := "", out := "", scene := "usage"
    index := 1
    while index <= A_Args.Length {
        option := A_Args[index]
        if (option = "--help" || option = "-h") {
            KnowledgeCli.Finish(OutPath, "用法：Reference.bat <key> [--scene usage|maintenance] [--out 路径]`n")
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
        throw Error("缺少知识 key；用法：Reference.bat <key> [--scene usage|maintenance] [--out 路径]")
    }
    OutPath := KnowledgeCli.OutPath(out, "Reference.txt")
    result := KnowledgeReadService.Reference(key, scene)
    KnowledgeCli.Finish(OutPath, result["text"])
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
