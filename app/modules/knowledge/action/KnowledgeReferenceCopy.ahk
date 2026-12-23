#Requires AutoHotkey v2.0

class KnowledgeReferenceCopy {
    static TemplatePath {
        get => KnowledgeRepository.DataRoot "\reference_copy.txt"
    }

    static Build(key, scene := "usage") {
        if Trim(key) = "" {
            throw Error("知识 key 为空")
        }
        if (scene != "usage" && scene != "maintenance") {
            throw Error("场景只接受 usage/maintenance：" scene)
        }
        itemDir := KnowledgeRepository.DataRoot "\" key
        if !DirExist(itemDir) {
            throw Error("知识目录不存在：" itemDir)
        }

        item := KnowledgeItem.FromDir(itemDir)
        if item.Name = "" {
            throw Error("知识缺 name：" key)
        }
        if item.Purpose = "" {
            throw Error("知识缺 purpose：" key)
        }

        name := item.Name
        if (scene = "maintenance") {
            bodyPath := KnowledgeRepository.MaintenancePath(key)
            if !FileExist(bodyPath) {
                throw Error("该知识无维护内容：" key)
            }
            if Trim(FileRead(bodyPath, "UTF-8")) = "" {
                throw Error("维护内容为空：" key)
            }
            name .= "（维护）"
        } else {
            bodyPath := KnowledgeRepository.BodyPath(key)
            if !FileExist(bodyPath) {
                throw Error("知识正文不存在：" bodyPath)
            }
            if Trim(FileRead(bodyPath, "UTF-8")) = "" {
                throw Error("知识正文为空：" key)
            }
        }
        if !FileExist(this.TemplatePath) {
            throw Error("公共引用文案不存在：" this.TemplatePath)
        }
        template := FileRead(this.TemplatePath, "UTF-8")
        if Trim(template) = "" {
            throw Error("公共引用文案为空")
        }

        values := Map(
            "name", name,
            "purpose", item.Purpose,
            "bodyPath", bodyPath,
            "referencesPath", KnowledgeRepository.ReferencesPath(key)
        )
        out := ""
        pos := 1
        while RegExMatch(template, "\{\{([A-Za-z][A-Za-z0-9_]*)\}\}", &match, pos) {
            out .= SubStr(template, pos, match.Pos - pos)
            if !values.Has(match[1]) {
                throw Error("公共引用文案含未知字段：" match[1])
            }
            out .= values[match[1]]
            pos := match.Pos + match.Len
        }
        out .= SubStr(template, pos)
        if (scene = "maintenance") {
            out .= "`n`n本内容是上述知识的维护说明；其使用正文：" KnowledgeRepository.BodyPath(key)
        }
        return out
    }

    static Copy(key, scene := "usage") {
        text := this.Build(key, scene)
        A_Clipboard := text
    }
}
