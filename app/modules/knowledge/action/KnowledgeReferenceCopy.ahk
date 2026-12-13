#Requires AutoHotkey v2.0

class KnowledgeReferenceCopy {
    static TemplatePath {
        get => KnowledgeRepository.DataRoot "\reference_copy.txt"
    }

    static Build(key) {
        if Trim(key) = "" {
            throw Error("知识 key 为空")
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

        bodyPath := KnowledgeRepository.BodyPath(key)
        if !FileExist(bodyPath) {
            throw Error("知识正文不存在：" bodyPath)
        }
        if Trim(FileRead(bodyPath, "UTF-8")) = "" {
            throw Error("知识正文为空：" key)
        }
        if !FileExist(this.TemplatePath) {
            throw Error("公共引用文案不存在：" this.TemplatePath)
        }
        template := FileRead(this.TemplatePath, "UTF-8")
        if Trim(template) = "" {
            throw Error("公共引用文案为空")
        }

        values := Map(
            "name", item.Name,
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
        return out
    }

    static Copy(key) {
        text := this.Build(key)
        A_Clipboard := text
    }
}
