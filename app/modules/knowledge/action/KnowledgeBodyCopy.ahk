#Requires AutoHotkey v2.0

class KnowledgeBodyCopy {
    static Build(key) {
        body := KnowledgeRepository.ReadBody(key)
        if Trim(body, " `t`r`n") = "" {
            throw Error("知识正文缺失或为空：" key)
        }
        if !RegExMatch(body, KnowledgeRepository.RefPattern) {
            return body
        }
        return this.Compose(key, body, KnowledgeRepository.ListReferences(key))
    }

    static BuildMaintenance(key) {
        body := KnowledgeRepository.ReadMaintenance(key)
        if Trim(body, " `t`r`n") = "" {
            throw Error("维护内容缺失或为空：" key)
        }
        text := RegExMatch(body, KnowledgeRepository.RefPattern)
            ? this.Compose(key, body, KnowledgeRepository.ListReferences(key))
            : body
        item := KnowledgeItem.FromDir(KnowledgeRepository.DataRoot "\" key)
        return text "`n`n---`n`n本内容是知识条目「" item.Name "」（" key "）的维护说明；其使用正文："
            . KnowledgeRepository.BodyPath(key)
    }

    static Compose(key, body, references) {
        labels := Map()
        out := ""
        appendix := ""
        pos := 1
        while RegExMatch(body, KnowledgeRepository.RefPattern, &match, pos) {
            ref := KnowledgeRepository.ResolveReference(references, key, match[1])
            if !labels.Has(ref.Id) {
                if Trim(ref.Body, " `t`r`n") = "" {
                    throw Error("细则正文为空：" key "/" ref.Id)
                }
                name := Trim(ref.Name) != "" ? ref.Name : ref.Id
                label := "细则 " (labels.Count + 1) "《" name "》"
                labels[ref.Id] := label
                appendix .= "`n`n---`n`n**" label "**`n`n" ref.Body
            }
            out .= SubStr(body, pos, match.Pos - pos) "文末" labels[ref.Id]
            pos := match.Pos + match.Len
        }
        return out SubStr(body, pos) appendix
    }
}
