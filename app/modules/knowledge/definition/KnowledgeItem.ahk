#Requires AutoHotkey v2.0

class KnowledgeItem {
    Key := ""
    Name := ""
    Purpose := ""
    Domain := ""
    Kind := ""
    Status := ""
    MergedInto := ""
    HasMaintenance := false
    HasHidden := false
    HiddenRaw := ""
    Hidden := false

    static FromDir(dir) {
        item := KnowledgeItem()
        SplitPath(dir, &name)
        item.Key := name

        metaPath := dir "\meta.json"
        if !FileExist(metaPath) {
            return item
        }
        try {
            data := JSON.Load(FileRead(metaPath, "UTF-8"))
        } catch {
            return item
        }

        item.Name := data.Has("name") ? _KnowledgeItemStr(data["name"]) : ""
        item.Purpose := data.Has("purpose") ? _KnowledgeItemStr(data["purpose"]) : ""
        item.Domain := data.Has("domain") ? _KnowledgeItemStr(data["domain"]) : ""
        item.Kind := data.Has("kind") ? _KnowledgeItemStr(data["kind"]) : ""
        item.Status := data.Has("status") ? _KnowledgeItemStr(data["status"]) : ""
        item.MergedInto := data.Has("mergedInto") ? _KnowledgeItemStr(data["mergedInto"]) : ""

        if data.Has("hidden") {
            item.HasHidden := true
            item.HiddenRaw := _KnowledgeItemStr(data["hidden"])
            item.Hidden := (item.HiddenRaw = "1" || item.HiddenRaw = "true")
        }
        item.HasMaintenance := FileExist(dir "\maintenance.txt") ? true : false
        return item
    }
}

_KnowledgeItemStr(value) {
    if (value = true) {
        return "true"
    }
    if (value = false) {
        return "false"
    }
    return String(value)
}
