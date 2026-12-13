#Requires AutoHotkey v2.0

class KnowledgeMaintenance {
    static Create(request) {
        key := this._Key(request)
        if DirExist(KnowledgeRepository.DataRoot "\" key) {
            throw Error("知识 key 已存在：" key)
        }
        files := this._WriteItem(key, request, "enabled")
        KnowledgeMaintenanceLog.Record("create", [key], "applied")
        return files
    }

    static Update(request) {
        key := this._Key(request)
        item := this._ExistingItem(key)
        files := this._WriteItem(key, request, item.Status, item.MergedInto)
        KnowledgeMaintenanceLog.Record("update", [key], "applied")
        return files
    }

    static Merge(request) {
        sourceKey := this._Required(request, "sourceKey")
        targetKey := this._Required(request, "targetKey")
        if sourceKey = targetKey {
            throw Error("来源与目标不能相同")
        }
        source := this._ExistingItem(sourceKey)
        target := this._ExistingItem(targetKey)
        if source.Hidden || target.Hidden {
            throw Error("隐藏样例不能参与合并")
        }
        if target.Status != "enabled" {
            throw Error("合并目标必须处于启用状态")
        }
        if !request.Has("target") {
            throw Error("合并请求缺 target 完整草稿")
        }
        targetRequest := request["target"]
        targetRequest["key"] := targetKey
        files := this._WriteItem(targetKey, targetRequest, "enabled")
        sourceRequest := Map(
            "name", source.Name,
            "purpose", source.Purpose,
            "domain", source.Domain,
            "kind", source.Kind,
            "body", "本知识已合并至「" targetRequest["name"] "」。目标key：" targetKey "`n目标正文：" KnowledgeRepository.BodyPath(targetKey) "`n"
        )
        files.Push(this._WriteItem(sourceKey, sourceRequest, "disabled", targetKey)*)
        KnowledgeMaintenanceLog.Record("merge", [sourceKey, targetKey], "applied")
        return files
    }

    static SetStatus(request) {
        key := this._Key(request)
        status := this._Required(request, "status")
        if (status != "enabled" && status != "disabled") {
            throw Error("status 只接受 enabled/disabled")
        }
        item := this._ExistingItem(key)
        if item.Hidden {
            throw Error("隐藏样例不能修改状态")
        }
        path := KnowledgeRepository.DataRoot "\" key "\meta.json"
        this._WriteText(path, this._MetaText(item.Name, item.Purpose, item.Domain, item.Kind, status, item.MergedInto))
        this._ValidateItem(key)
        KnowledgeMaintenanceLog.Record("set_status", [key], "applied")
        return [path]
    }

    static Delete(request) {
        key := this._Key(request)
        item := this._ExistingItem(key)
        if item.Hidden {
            throw Error("隐藏样例不能删除")
        }
        if item.Status != "disabled" {
            throw Error("只有已停用知识才能永久删除：" key)
        }
        for other in KnowledgeRepository.ListItems() {
            if other.Key != key && other.MergedInto = key {
                throw Error("存在指向该目标的合并来源，请先处理：" other.Key)
            }
        }
        path := KnowledgeRepository.DataRoot "\" key
        DirDelete(path, true)
        if DirExist(path) {
            throw Error("知识目录删除失败：" path)
        }
        KnowledgeMaintenanceLog.Record("delete", [key], "applied")
        return [path]
    }

    static _WriteItem(key, request, status, mergedInto := "") {
        name := this._Required(request, "name")
        purpose := this._Required(request, "purpose")
        domain := this._Required(request, "domain")
        kind := this._Required(request, "kind")
        body := this._Required(request, "body")
        itemDir := KnowledgeRepository.DataRoot "\" key
        if !DirExist(itemDir) {
            DirCreate(itemDir)
        }
        files := []
        metaPath := itemDir "\meta.json"
        bodyPath := itemDir "\body.txt"
        this._WriteText(metaPath, this._MetaText(name, purpose, domain, kind, status, mergedInto))
        files.Push(metaPath)
        this._WriteText(bodyPath, body)
        files.Push(bodyPath)

        references := request.Has("references") ? request["references"] : []
        if !(references is Array) {
            throw Error("references 必须是数组")
        }
        keep := Map()
        for reference in references {
            id := this._Required(reference, "id")
            if !RegExMatch(id, "^[A-Za-z0-9_-]+$") {
                throw Error("细则 id 格式无效：" id)
            }
            refName := this._Required(reference, "name")
            refPurpose := this._Required(reference, "purpose")
            refBody := this._Required(reference, "body")
            refDir := KnowledgeRepository.ReferencesPath(key) "\" id
            if !DirExist(refDir) {
                DirCreate(refDir)
            }
            refMeta := "{ " JsonConfigWriter.Quote("name") ": " JsonConfigWriter.Quote(refName)
                . ", " JsonConfigWriter.Quote("purpose") ": " JsonConfigWriter.Quote(refPurpose) " }`n"
            refMetaPath := refDir "\meta.json"
            refBodyPath := refDir "\body.md"
            this._WriteText(refMetaPath, refMeta)
            this._WriteText(refBodyPath, refBody)
            files.Push(refMetaPath, refBodyPath)
            keep[id] := true
        }
        refRoot := KnowledgeRepository.ReferencesPath(key)
        if DirExist(refRoot) {
            Loop Files, refRoot "\*", "D" {
                if !keep.Has(A_LoopFileName) {
                    DirDelete(A_LoopFileFullPath, true)
                }
            }
        }
        this._ValidateItem(key)
        return files
    }

    static _ValidateItem(key) {
        itemDir := KnowledgeRepository.DataRoot "\" key
        meta := JSON.Load(FileRead(itemDir "\meta.json", "UTF-8"))
        for field in ["name", "purpose", "domain", "kind", "status"] {
            if !meta.Has(field) || Trim(String(meta[field])) = "" {
                throw Error("写后元数据缺字段：" field)
            }
        }
        if (meta["status"] != "enabled" && meta["status"] != "disabled") {
            throw Error("写后状态无效")
        }
        if Trim(FileRead(itemDir "\body.txt", "UTF-8")) = "" {
            throw Error("写后正文为空")
        }
        body := FileRead(itemDir "\body.txt", "UTF-8")
        pos := 1
        while RegExMatch(body, KnowledgeRepository.RefPattern, &match, pos) {
            refBody := KnowledgeRepository.ReferencesPath(key) "\" match[1] "\body.md"
            if !FileExist(refBody) || Trim(FileRead(refBody, "UTF-8")) = "" {
                throw Error("写后引用缺失：" match[1])
            }
            pos := match.Pos + match.Len
        }
    }

    static _MetaText(name, purpose, domain, kind, status, mergedInto := "") {
        text := "{ "
        text .= JsonConfigWriter.Quote("name") ": " JsonConfigWriter.Quote(name) ", "
        text .= JsonConfigWriter.Quote("purpose") ": " JsonConfigWriter.Quote(purpose) ", "
        text .= JsonConfigWriter.Quote("domain") ": " JsonConfigWriter.Quote(domain) ", "
        text .= JsonConfigWriter.Quote("kind") ": " JsonConfigWriter.Quote(kind) ", "
        text .= JsonConfigWriter.Quote("status") ": " JsonConfigWriter.Quote(status)
        if mergedInto != "" {
            text .= ", " JsonConfigWriter.Quote("mergedInto") ": " JsonConfigWriter.Quote(mergedInto)
        }
        return text " }`n"
    }

    static _WriteText(path, text) {
        parent := RegExReplace(path, "\\[^\\]+$", "")
        if !DirExist(parent) {
            DirCreate(parent)
        }
        JsonConfigWriter.WriteAtomic(path, text)
    }

    static _ExistingItem(key) {
        itemDir := KnowledgeRepository.DataRoot "\" key
        if !DirExist(itemDir) {
            throw Error("知识不存在：" key)
        }
        return KnowledgeItem.FromDir(itemDir)
    }

    static _Key(request) {
        key := this._Required(request, "key")
        if !RegExMatch(key, "^[A-Za-z0-9_-]+$") {
            throw Error("知识 key 格式无效：" key)
        }
        return key
    }

    static _Required(request, field) {
        if !request.Has(field) || Trim(String(request[field])) = "" {
            throw Error("请求缺必填字段：" field)
        }
        return String(request[field])
    }
}
