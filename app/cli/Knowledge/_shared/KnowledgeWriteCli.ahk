#Requires AutoHotkey v2.0

class KnowledgeWriteCli {
    static LoadRequest(path) {
        if Trim(path) = "" {
            throw Error("缺少 --request 请求文件")
        }
        if !FileExist(path) {
            throw Error("请求文件不存在：" path)
        }
        request := JSON.Load(FileRead(path, "UTF-8"))
        if !(request is Map) {
            throw Error("请求JSON必须是对象")
        }
        return request
    }

    static Record(operation, request, result, message := "") {
        keys := request.Has("key") ? [request["key"]] : []
        detail := operation = "update" ? request.Get("scene", "usage") : request.Get("id", "")
        KnowledgeMaintenanceLog.Record(operation, keys, result, message, detail)
    }

    static Run(operation) {
        global OutPath
        requestPath := "", out := "", request := Map()
        try {
            index := 1
            while index <= A_Args.Length {
                option := A_Args[index]
                if (option = "--help" || option = "-h") {
                    KnowledgeCli.Finish(OutPath, "用法：<入口>.bat --request 请求.json [--out 产物路径]`n调用即执行，AI须先获得用户执行指令。`n")
                } else if (option = "--request" || option = "--out") {
                    index++
                    value := KnowledgeCli.RequireValue(A_Args, index, option)
                    if option = "--request" {
                        requestPath := value
                    } else {
                        out := value
                    }
                } else {
                    throw Error("不认识的参数：" option)
                }
                index++
            }
            OutPath := KnowledgeCli.OutPath(out, operation ".txt")
            request := this.LoadRequest(requestPath)
            files := KnowledgeMaintenance.Execute(operation, request)
            output := this.SuccessText(operation, files)
            try {
                this.Record(operation, request, files.Length ? "applied" : "unchanged")
            } catch as logError {
                output .= "数据操作已完成，请勿重复执行。维护日志失败：" logError.Message "`n"
            }
        } catch as e {
            try this.Record(operation, request, "failed", e.Message)
            KnowledgeCli.Fail(OutPath, e.Message)
        }
        KnowledgeCli.Finish(OutPath, output)
    }

    static SuccessText(operation, files) {
        text := "OK`n操作：" operation "`n`n实际变化：`n"
        if !files.Length
            text .= "没有变化`n"
        for path in files {
            text .= "- " path "`n"
        }
        return text
    }
}
