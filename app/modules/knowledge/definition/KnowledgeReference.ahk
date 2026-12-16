#Requires AutoHotkey v2.0

class KnowledgeReference {
    Id := ""
    Name := ""
    Purpose := ""
    Path := ""
    Body := ""
    HasBody := false

    static FromDir(dir) {
        reference := KnowledgeReference()
        SplitPath(dir, &name)
        reference.Id := name
        reference.Path := dir "\body.md"

        metaPath := dir "\meta.json"
        if FileExist(metaPath) {
            try {
                data := JSON.Load(FileRead(metaPath, "UTF-8"))
                reference.Name := data.Has("name") ? _KnowledgeReferenceStr(data["name"]) : ""
                reference.Purpose := data.Has("purpose") ? _KnowledgeReferenceStr(data["purpose"]) : ""
            }
        }

        if FileExist(reference.Path) {
            reference.HasBody := true
            try {
                reference.Body := FileRead(reference.Path, "UTF-8")
            } catch as e {
                throw Error("读取细则失败：" reference.Path " / " e.Message)
            }
        }
        return reference
    }
}

_KnowledgeReferenceStr(value) {
    if (value = true) {
        return "true"
    }
    if (value = false) {
        return "false"
    }
    return String(value)
}
