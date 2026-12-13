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

global OutPath := KnowledgeCli.OutPath("", "Stats.md")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    domain := "", kind := "", status := "enabled", out := ""
    index := 1
    while index <= A_Args.Length {
        option := A_Args[index]
        if (option = "--help" || option = "-h") {
            KnowledgeCli.Finish(OutPath, KnowledgeCli.Header("知识库人工复制统计") "用法：Stats.bat [--domain 归属] [--kind 性质] [--status enabled|disabled|all] [--out 路径]`n")
        }
        if (option = "--domain" || option = "--kind" || option = "--status" || option = "--out") {
            index++
            value := KnowledgeCli.RequireValue(A_Args, index, option)
            switch option {
                case "--domain": domain := value
                case "--kind": kind := value
                case "--status": status := value
                case "--out": out := value
            }
        } else {
            throw Error("不认识的参数：" option)
        }
        index++
    }
    OutPath := KnowledgeCli.OutPath(out, "Stats.md")
    result := KnowledgeReadService.Stats(domain, kind, status)
    text := KnowledgeCli.Header("知识库人工复制统计")
    text .= "口径：仅统计人在F5中成功复制正文或引用；AI查询不写取用日志。历史未记录部分保持未知。`n`n"
    text .= "归属=" (domain != "" ? domain : "全部") "；性质=" (kind != "" ? kind : "全部") "；状态=" status "`n`n"
    text .= "知识数：" result["count"] "`n`n"
    if result["count"] > 0 {
        text .= "| key | 名称 | 近30天 | 近一年 | 累计 | 最近复制 |`n|---|---|---|---|---|---|`n"
        for item in result["items"] {
            stats := item["stats"]
            last := stats["lastCopiedAt"] != "" ? stats["lastCopiedAt"] : "—"
            text .= "| " KnowledgeCli.Escape(item["key"]) " | " KnowledgeCli.Escape(item["name"])
                . " | " stats["copiesLast30Days"] " | " stats["copiesLastYear"]
                . " | " stats["totalCopies"] " | " KnowledgeCli.Escape(last) " |`n"
        }
    }
    KnowledgeCli.Finish(OutPath, text)
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
