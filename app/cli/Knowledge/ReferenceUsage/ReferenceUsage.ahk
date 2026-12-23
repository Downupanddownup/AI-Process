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

global OutPath := KnowledgeCli.OutPath("", "ReferenceUsage.md")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    key := "", id := "", out := "", i := 1
    while i <= A_Args.Length {
        arg := A_Args[i++]
        switch arg {
            case "--help", "-h": KnowledgeCli.Finish(OutPath, "ReferenceUsage.bat <key> [--id 细则ID] [--out 路径]")
            case "--id": id := KnowledgeCli.RequireValue(A_Args, i++, arg)
            case "--out": out := KnowledgeCli.RequireValue(A_Args, i++, arg)
            default:
                if key != "" || SubStr(arg, 1, 2) = "--"
                    throw Error("无法识别参数：" arg)
                key := arg
        }
    }
    OutPath := KnowledgeCli.OutPath(out, "ReferenceUsage.md")
    rows := KnowledgeReadService.ReferenceUsage(key, id)
    text := KnowledgeCli.Header("细则引用范围 " key)
    text .= "| 细则 | 状态 | 使用正文行号 | 维护正文行号 |`n|---|---|---|---|`n"
    for name, row in rows {
        state := !row.present ? "缺失" : row.usage.Length || row.maintenance.Length ? "已引用" : "未引用"
        text .= "| " KnowledgeCli.Escape(name) " | " state " | " KnowledgeCli.Join(row.usage)
            . " | " KnowledgeCli.Join(row.maintenance) " |`n"
    }
    KnowledgeCli.Finish(OutPath, text)
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
