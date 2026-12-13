#Requires AutoHotkey v2.0

class KnowledgeValidator {
    static Check(key) {
        problems := []
        itemDir := KnowledgeRepository.DataRoot "\" key
        metaPath := itemDir "\meta.json"
        if !FileExist(metaPath) {
            problems.Push(key " / meta.json / 不存在")
        } else {
            item := KnowledgeItem.FromDir(itemDir)
            if item.Name = "" {
                problems.Push(key " / meta.json / 缺 name")
            }
            if item.Purpose = "" {
                problems.Push(key " / meta.json / 缺 purpose")
            }
            if item.Hidden {
                if (item.Status != "" && item.Status != "enabled" && item.Status != "disabled") {
                    problems.Push(key " / meta.json / status 无效：" item.Status)
                }
            } else {
                if Trim(item.Domain) = "" {
                    problems.Push(key " / meta.json / 真实知识缺 domain")
                }
                if Trim(item.Kind) = "" {
                    problems.Push(key " / meta.json / 真实知识缺 kind")
                }
                if (item.Status != "enabled" && item.Status != "disabled") {
                    problems.Push(key " / meta.json / status 只接受 enabled/disabled")
                }
            }
            if (item.HasHidden && item.HiddenRaw != "1" && item.HiddenRaw != "0"
                && item.HiddenRaw != "true" && item.HiddenRaw != "false") {
                problems.Push(key " / meta.json / hidden 只接受 true/false，实际为 " item.HiddenRaw)
            }
            try {
                raw := JSON.Load(FileRead(metaPath, "UTF-8"))
                if raw.Has("key") && _KnowledgeValidatorStr(raw["key"]) != key {
                    problems.Push(key " / meta.json / key 与目录名不一致：" _KnowledgeValidatorStr(raw["key"]))
                }
                if raw.Has("category") {
                    problems.Push(key " / meta.json / 旧 category 尚未迁移为 domain+kind")
                }
                if raw.Has("mergedInto") {
                    targetKey := _KnowledgeValidatorStr(raw["mergedInto"])
                    if targetKey = "" || targetKey = key {
                        problems.Push(key " / meta.json / mergedInto 无效：" targetKey)
                    } else if !DirExist(KnowledgeRepository.DataRoot "\" targetKey) {
                        problems.Push(key " / meta.json / mergedInto 目标不存在：" targetKey)
                    }
                    if item.Status != "disabled" {
                        problems.Push(key " / meta.json / 有 mergedInto 的来源必须为 disabled")
                    }
                }
            } catch {
                problems.Push(key " / meta.json / JSON 无法解析")
            }
        }

        bodyPath := itemDir "\body.txt"
        if !FileExist(bodyPath) {
            problems.Push(key " / body.txt / 不存在")
        } else if Trim(FileRead(bodyPath, "UTF-8")) = "" {
            problems.Push(key " / body.txt / 为空")
        }

        references := KnowledgeRepository.ListReferences(key)
        for reference in references {
            if !reference.HasBody {
                problems.Push(key " / references/" reference.Id " / 缺 body.md")
                continue
            }
            if RegExMatch(reference.Body, "\{\{ref:") {
                problems.Push(key " / references/" reference.Id "/body.md / 细则内不得再写 {{ref:}}")
            }
        }

        body := KnowledgeRepository.ReadBody(key)
        pos := 1
        while RegExMatch(body, KnowledgeRepository.RefPattern, &match, pos) {
            id := match[1]
            if KnowledgeRepository.FindReference(key, id) = "" {
                problems.Push(key " / body.txt / 引用不存在：" id)
            }
            pos := match.Pos + match.Len
        }
        return problems
    }

    static CheckAll() {
        problems := this.CheckReferenceCopyTemplate()
        canBuildReference := problems.Length = 0
        sharedBuildFailed := false

        for dir in KnowledgeRepository.ListAllDirs() {
            SplitPath(dir, &key)
            itemProblems := this.Check(key)
            for problem in itemProblems {
                problems.Push(problem)
            }
            if itemProblems.Length > 0 || !canBuildReference || sharedBuildFailed {
                continue
            }
            try {
                KnowledgeReferenceCopy.Build(key)
            } catch as e {
                if InStr(e.Message, "公共引用文案") = 1 {
                    problems.Push("共享 / reference_copy.txt / " e.Message)
                    sharedBuildFailed := true
                } else {
                    problems.Push(key " / reference_copy.txt / " e.Message)
                }
            }
        }

        try {
            KnowledgeCopyLog.ReadEvents()
        } catch as e {
            problems.Push("logs/copies.jsonl / " e.Message)
        }
        try {
            KnowledgeMaintenanceLog.ReadEvents()
        } catch as e {
            problems.Push("logs/maintenance.jsonl / " e.Message)
        }
        return problems
    }

    static CheckReferenceCopyTemplate() {
        path := KnowledgeReferenceCopy.TemplatePath
        if !FileExist(path) {
            return ["共享 / reference_copy.txt / 不存在"]
        }
        try {
            if Trim(FileRead(path, "UTF-8")) = "" {
                return ["共享 / reference_copy.txt / 为空"]
            }
        } catch as e {
            return ["共享 / reference_copy.txt / 无法读取：" e.Message]
        }
        return []
    }

    static CountItems() {
        return KnowledgeRepository.ListAllDirs().Length
    }
}

_KnowledgeValidatorStr(value) {
    if (value = true) {
        return "true"
    }
    if (value = false) {
        return "false"
    }
    return String(value)
}
