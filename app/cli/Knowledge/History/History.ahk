#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
#Include %A_ScriptDir%\..\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\maintenance\KnowledgeMaintenanceLog.ahk
#Include %A_ScriptDir%\..\_shared\KnowledgeCli.ahk

global OutPath := KnowledgeCli.OutPath("", "History.md")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
SetTimer((*) => KnowledgeCli.Fail(OutPath, "查询超时"), -60000)

try {
    key := "", operation := "", out := ""
    index := 1
    while index <= A_Args.Length {
        option := A_Args[index]
        if (option = "--help" || option = "-h") {
            KnowledgeCli.Finish(OutPath, "用法：History.bat [--key 知识key] [--operation 操作] [--out 路径]`n")
        } else if (option = "--key" || option = "--operation" || option = "--out") {
            index++
            value := KnowledgeCli.RequireValue(A_Args, index, option)
            switch option {
                case "--key": key := value
                case "--operation": operation := value
                case "--out": out := value
            }
        } else {
            throw Error("不认识的参数：" option)
        }
        index++
    }
    OutPath := KnowledgeCli.OutPath(out, "History.md")
    events := KnowledgeMaintenanceLog.ReadEvents(key, operation)
    text := KnowledgeCli.Header("知识库维护历史")
    text .= "事件数：" events.Length "`n`n"
    if events.Length > 0 {
        text .= "| 时间 | 操作 | 场景或细则 | keys | 结果 | 错误 |`n|---|---|---|---|---|---|`n"
        index := events.Length
        while index >= 1 {
            event := events[index]
            text .= "| " event["time"] " | " event["operation"] " | " KnowledgeCli.Escape(event.Get("detail", "")) " | " KnowledgeCli.Join(event["keys"])
                . " | " event["result"] " | " KnowledgeCli.Escape(event.Has("error") ? event["error"] : "") " |`n"
            index--
        }
    }
    KnowledgeCli.Finish(OutPath, text)
} catch as e {
    KnowledgeCli.Fail(OutPath, e.Message)
}
