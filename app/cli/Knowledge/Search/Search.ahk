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

global OutPath := KnowledgeCli.OutPath("", "Search.md")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    keyword := "", domain := "", kind := "", status := "enabled", out := ""
    index := 1
    while index <= A_Args.Length {
        option := A_Args[index]
        if (option = "--help" || option = "-h") {
            KnowledgeCli.Finish(OutPath, KnowledgeCli.Header("知识库组合检索") "用法：Search.bat [--domain 归属] [--kind 性质] [--status enabled|disabled|all] [--keyword 文本] [--out 路径]`n")
        }
        if (option = "--domain" || option = "--kind" || option = "--status" || option = "--keyword" || option = "--out") {
            index++
            value := KnowledgeCli.RequireValue(A_Args, index, option)
            switch option {
                case "--domain": domain := value
                case "--kind": kind := value
                case "--status": status := value
                case "--keyword": keyword := value
                case "--out": out := value
            }
        } else {
            throw Error("不认识的参数：" option)
        }
        index++
    }
    OutPath := KnowledgeCli.OutPath(out, "Search.md")
    result := KnowledgeReadService.Search(keyword, domain, kind, status)
    text := KnowledgeCli.Header("知识库组合检索")
    filters := result["filters"]
    text .= "条件：归属=" (filters["domain"] != "" ? filters["domain"] : "全部")
        . "；性质=" (filters["kind"] != "" ? filters["kind"] : "全部")
        . "；状态=" filters["status"] "；关键词=" (filters["keyword"] != "" ? filters["keyword"] : "—") "`n`n"
    text .= "匹配：" result["count"] " 条。隐藏样例不参与普通查询。`n`n"
    if result["count"] > 0 {
        text .= KnowledgeCli.SummaryTable(result["items"])
    }
    KnowledgeCli.Finish(OutPath, text)
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
