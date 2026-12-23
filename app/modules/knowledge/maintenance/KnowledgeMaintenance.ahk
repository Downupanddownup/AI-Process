#Requires AutoHotkey v2.0

class KnowledgeMaintenance {
    static Execute(operation, request) {
        key := this.Identifier(request, "key")
        lock := DllCall("CreateMutexW", "ptr", 0, "int", 1, "str", "Local\AIProcessKnowledgeWrite", "ptr")
        busy := A_LastError = 183
        if !lock || busy {
            if lock
                DllCall("CloseHandle", "ptr", lock)
            throw Error("知识库写入忙，请重新核实后再试")
        }
        try {
            if operation = "delete"
                files := this.Delete(key, request)
            else
                files := KnowledgeChange.Apply(key, operation, request, ObjBindMethod(this, "Prepare"))
            return files
        } finally {
            DllCall("ReleaseMutex", "ptr", lock)
            DllCall("CloseHandle", "ptr", lock)
        }
    }

    ; 返回需发布的相对路径。所有改动只作用于候选目录。
    static Prepare(dir, operation, request) {
        switch operation {
            case "create":
                this.Fields(request, "key name purpose domain kind body references")
                meta := Map("status", "enabled")
                for field in ["name","purpose","domain","kind"]
                    meta[field] := this.Required(request, field)
                this.WriteMeta(dir, meta)
                this.Write(dir "\body.txt", this.Required(request, "body"))
                refs := request.Get("references", [])
                if !(refs is Array)
                    throw Error("references 必须是数组")
                for ref in refs {
                    if !(ref is Map)
                        throw Error("初始细则必须是对象")
                    this.PrepareReference(dir, "create_reference", ref, true)
                }
                return ""
            case "update":
                this.Fields(request, "key scene body")
                part := "\" KnowledgeRepository.SceneFile(request.Get("scene", "usage"))
                this.Write(dir part, this.Required(request, "body"))
                return part
            case "remove_maintenance":
                this.Fields(request, "key")
                if FileExist(dir "\maintenance.txt")
                    FileDelete(dir "\maintenance.txt")
                return "\maintenance.txt"
            case "update_meta", "set_status":
                meta := JSON.Load(FileRead(dir "\meta.json", "UTF-8"))
                if operation = "set_status" {
                    this.Fields(request, "key status")
                    if KnowledgeItem.FromDir(dir).Hidden
                        throw Error("隐藏样例不能修改状态")
                    status := this.Required(request, "status")
                    if status != "enabled" && status != "disabled"
                        throw Error("status 只接受 enabled/disabled")
                    meta["status"] := status
                } else {
                    this.Fields(request, "key name purpose domain kind")
                    if request.Count < 2
                        throw Error("缺少需要更新的公共字段")
                    for field in ["name","purpose","domain","kind"] {
                        if request.Has(field)
                            meta[field] := this.Required(request, field)
                    }
                }
                this.WriteMeta(dir, meta)
                return "\meta.json"
            case "create_reference", "update_reference", "delete_reference":
                return this.PrepareReference(dir, operation, request)
            default:
                throw Error("未知维护操作：" operation)
        }
    }

    static PrepareReference(dir, operation, request, initial := false) {
        fields := operation = "delete_reference" ? "id" : "id name purpose body"
        this.Fields(request, (initial ? "" : "key ") fields)
        id := this.Identifier(request, "id")
        part := "\references\" id
        refDir := dir part
        if operation = "create_reference" {
            if FileExist(refDir)
                throw Error("细则已存在：" id)
            DirCreate(refDir)
        } else if !DirExist(refDir) {
            throw Error("细则不存在：" id)
        }
        if operation = "delete_reference" {
            row := KnowledgeRepository.ReferenceUsage(dir)[id]
            locations := KnowledgeRepository.UsageLocations(row)
            if locations != ""
                throw Error("不能删除仍被引用的细则：" id " / " locations)
            DirDelete(refDir, true)
        } else {
            meta := Map("name", this.Required(request, "name"), "purpose", this.Required(request, "purpose"))
            this.WriteMeta(refDir, meta)
            this.Write(refDir "\body.md", this.Required(request, "body"))
        }
        return part
    }

    static Delete(key, request) {
        this.Fields(request, "key")
        path := KnowledgeRepository.DataRoot "\" key
        if !DirExist(path)
            throw Error("知识不存在：" key)
        item := KnowledgeItem.FromDir(path)
        if item.Hidden || item.Status != "disabled"
            throw Error("只有已停用的非隐藏知识才能永久删除：" key)
        for other in KnowledgeRepository.ListItems() {
            if other.Key != key && other.MergedInto = key
                throw Error("存在指向该目标的合并来源，请先处理：" other.Key)
        }
        if InStr(FileExist(path), "L") || InStr(FileExist(KnowledgeRepository.DataRoot), "L")
            throw Error("拒绝删除链接目录")
        KnowledgeChange.Snapshot(path)
        DirDelete(path, true)
        return [path]
    }

    static Fields(request, allowed) {
        for field in request {
            if !RegExMatch(field, "^[a-z]+$") || !InStr(" " allowed " ", " " field " ", true)
                throw Error("不支持字段 " field "；正文用 Update(key,scene,body)，公共信息用 UpdateMeta，细则用 CreateReference/UpdateReference/DeleteReference。")
        }
    }

    static Identifier(request, field) {
        value := this.Required(request, field)
        if !RegExMatch(value, "^[A-Za-z0-9_-]+\z") || RegExMatch(value, "i)^(CON|PRN|AUX|NUL|COM\d|LPT\d)$")
            throw Error(field " 格式无效：" value)
        return value
    }

    static Required(request, field) {
        if !request.Has(field) || !(request[field] is String) || Trim(request[field], " `t`r`n") = ""
            throw Error("请求缺非空文本字段：" field)
        return request[field]
    }

    static WriteMeta(dir, meta) {
        previous := JSON.EscapeUnicode
        try {
            JSON.EscapeUnicode := false
            this.Write(dir "\meta.json", JSON.Dump(meta) "`n")
        } finally {
            JSON.EscapeUnicode := previous
        }
    }

    static Write(path, text) {
        file := FileOpen(path, "w", "UTF-8-RAW")
        file.Write(text)
        file.Close()
        if !(FileRead(path, "UTF-8") == text)
            throw Error("候选文件内容不完整：" path)
    }
}
