#Requires AutoHotkey v2.0

class KnowledgeReadService {
    static Classifications() {
        items := KnowledgeQuery.Filter(KnowledgeRepository.ListItems())
        groups := Map()
        for item in items {
            groupKey := item.Domain "`n" item.Kind
            if !groups.Has(groupKey) {
                groups[groupKey] := Map("domain", item.Domain, "kind", item.Kind, "items", [])
            }
            groups[groupKey]["items"].Push(this._Summary(item))
        }
        values := KnowledgeQuery.ClassificationValues(items)
        return Map(
            "domains", values["domains"],
            "kinds", values["kinds"],
            "groupCount", groups.Count,
            "itemCount", items.Length,
            "groups", groups
        )
    }

    static Search(keyword := "", domain := "", kind := "", status := "enabled") {
        this._ValidateStatus(status)
        items := KnowledgeQuery.Filter(KnowledgeRepository.ListItems(), keyword, domain, kind, status != "enabled")
        if status != "all" {
            filtered := []
            for item in items {
                if item.Status = status {
                    filtered.Push(item)
                }
            }
            items := filtered
        }
        stats := KnowledgeCopyStats.Calculate(KnowledgeCopyLog.ReadEvents())
        summaries := []
        for item in items {
            summaries.Push(this._Summary(item, stats))
        }
        return Map(
            "filters", Map("keyword", keyword, "domain", domain, "kind", kind, "status", status),
            "count", summaries.Length,
            "items", summaries
        )
    }

    static Show(key, scene := "usage") {
        KnowledgeRepository.SceneFile(scene)
        item := this._FindUsable(key)
        references := []
        for reference in KnowledgeRepository.ListReferences(item.Key) {
            references.Push(Map(
                "id", reference.Id,
                "name", reference.Name,
                "purpose", reference.Purpose,
                "path", reference.Path,
                "hasBody", reference.HasBody
            ))
        }
        if (scene = "maintenance") {
            if !KnowledgeRepository.HasMaintenance(item.Key) {
                throw Error("该知识无维护内容：" item.Key)
            }
            return Map(
                "item", this._Summary(item),
                "scene", scene,
                "bodyPath", KnowledgeRepository.MaintenancePath(item.Key),
                "usageBodyPath", KnowledgeRepository.BodyPath(item.Key),
                "body", KnowledgeRepository.RenderMaintenance(item.Key),
                "references", references
            )
        }
        return Map(
            "item", this._Summary(item),
            "scene", scene,
            "bodyPath", KnowledgeRepository.BodyPath(item.Key),
            "body", KnowledgeRepository.RenderBody(item.Key),
            "references", references
        )
    }

    static Reference(key, scene := "usage") {
        KnowledgeRepository.SceneFile(scene)
        item := this._FindUsable(key)
        return Map("item", this._Summary(item), "text", KnowledgeReferenceCopy.Build(item.Key, scene))
    }

    static Stats(domain := "", kind := "", status := "enabled") {
        return this.Search("", domain, kind, status)
    }

    static _Summary(item, stats := "") {
        summary := Map(
            "key", item.Key,
            "name", item.Name,
            "purpose", item.Purpose,
            "domain", item.Domain,
            "kind", item.Kind,
            "status", item.Status,
            "hasMaintenance", item.HasMaintenance
        )
        if stats != "" {
            summary["stats"] := KnowledgeCopyStats.ForKey(stats, item.Key)
        }
        return summary
    }

    static _FindUsable(key) {
        if Trim(key) = "" {
            throw Error("缺少知识 key")
        }
        for item in KnowledgeRepository.ListItems() {
            if item.Key != key {
                continue
            }
            if item.Hidden {
                throw Error("隐藏样例不作为普通知识查询：" key)
            }
            if item.Status = "disabled" {
                throw Error("知识已停用：" key)
            }
            if item.Status != "enabled" {
                throw Error("知识状态无效：" key)
            }
            return item
        }
        throw Error("知识不存在：" key)
    }

    static ReferenceUsage(key, id := "") {
        item := this._FindUsable(key)
        rows := KnowledgeRepository.ReferenceUsage(KnowledgeRepository.DataRoot "\" item.Key)
        if id = ""
            return rows
        if !rows.Has(id)
            throw Error("未找到细则或引用：" id)
        return Map(id, rows[id])
    }

    static _ValidateStatus(status) {
        if (status != "enabled" && status != "disabled" && status != "all") {
            throw Error("status 只接受 enabled/disabled/all")
        }
    }
}
