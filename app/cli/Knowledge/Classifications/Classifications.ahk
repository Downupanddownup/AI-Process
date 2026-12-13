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

global OutPath := KnowledgeCli.OutPath("", "Classifications.md")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    out := ""
    index := 1
    while index <= A_Args.Length {
        if A_Args[index] = "--out" {
            index++
            out := KnowledgeCli.RequireValue(A_Args, index, "--out")
        } else if (A_Args[index] = "--help" || A_Args[index] = "-h") {
            KnowledgeCli.Finish(OutPath, KnowledgeCli.Header("知识库分类清单") "用法：Classifications.bat [--out 路径]`n")
        } else {
            throw Error("不认识的参数：" A_Args[index])
        }
        index++
    }
    OutPath := KnowledgeCli.OutPath(out, "Classifications.md")
    result := KnowledgeReadService.Classifications()
    text := KnowledgeCli.Header("知识库分类清单")
    text .= "默认只包含启用且非隐藏的真实知识。`n`n"
    text .= "主归属：" KnowledgeCli.Join(result["domains"]) "`n`n"
    text .= "主性质：" KnowledgeCli.Join(result["kinds"]) "`n`n"
    text .= "分类数：" result["groupCount"] "；知识数：" result["itemCount"] "`n`n"
    for _, group in result["groups"] {
        text .= "## " group["domain"] " / " group["kind"] "`n`n"
        text .= KnowledgeCli.SummaryTable(group["items"], false) "`n"
    }
    KnowledgeCli.Finish(OutPath, text)
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
