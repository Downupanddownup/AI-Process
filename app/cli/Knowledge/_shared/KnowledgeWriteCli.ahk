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

    static Execute(operation, request) {
        switch operation {
            case "create": return KnowledgeMaintenance.Create(request)
            case "update": return KnowledgeMaintenance.Update(request)
            case "merge": return KnowledgeMaintenance.Merge(request)
            case "set_status": return KnowledgeMaintenance.SetStatus(request)
            case "delete": return KnowledgeMaintenance.Delete(request)
            default: throw Error("未知维护操作：" operation)
        }
    }

    static RecordFailure(operation, request, message) {
        keys := []
        if request is Map {
            if request.Has("key") {
                keys.Push(String(request["key"]))
            }
            if request.Has("sourceKey") {
                keys.Push(String(request["sourceKey"]))
            }
            if request.Has("targetKey") {
                keys.Push(String(request["targetKey"]))
            }
        }
        try {
            KnowledgeMaintenanceLog.Record(operation, keys, "failed", message)
        }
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
            files := this.Execute(operation, request)
            KnowledgeCli.Finish(OutPath, this.SuccessText(operation, files))
        } catch as e {
            this.RecordFailure(operation, request, e.Message)
            KnowledgeCli.Fail(OutPath, e.Message)
        }
    }

    static SuccessText(operation, files) {
        text := "OK`n操作：" operation "`n`n实际变化：`n"
        for path in files {
            text .= "- " path "`n"
        }
        return text
    }
}
