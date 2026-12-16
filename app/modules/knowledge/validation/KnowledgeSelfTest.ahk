#Requires AutoHotkey v2.0

class KnowledgeSelfTest {
    static Run() {
        problems := []
        this._CheckBodyCopy(problems)
        general := KnowledgeItem()
        general.Key := "general"
        general.Name := "Alpha Report"
        general.Purpose := "形成报告"
        general.Domain := "通用"
        general.Kind := "协作流程"
        general.Status := "enabled"

        skill := KnowledgeItem()
        skill.Key := "skill"
        skill.Name := "仓库检索"
        skill.Purpose := "定位主题"
        skill.Domain := "AI Process"
        skill.Kind := "技能"
        skill.Status := "enabled"

        disabled := KnowledgeItem()
        disabled.Key := "disabled"
        disabled.Name := "旧知识"
        disabled.Domain := "通用"
        disabled.Kind := "概念澄清"
        disabled.Status := "disabled"

        hidden := KnowledgeItem()
        hidden.Key := "sample"
        hidden.Name := "样例"
        hidden.Hidden := true
        items := [general, skill, disabled, hidden]

        this._Expect(problems, KnowledgeQuery.Filter(items).Length = 2, "默认查询应只返回启用且非隐藏知识")
        this._Expect(problems, KnowledgeQuery.Filter(items, "", "通用").Length = 1, "归属筛选错误")
        this._Expect(problems, KnowledgeQuery.Filter(items, "", "", "技能").Length = 1, "性质筛选错误")
        this._Expect(problems, KnowledgeQuery.Filter(items, "REPORT").Length = 1, "关键词应忽略大小写并匹配名称")
        this._Expect(problems, KnowledgeQuery.Filter(items, "定位").Length = 1, "关键词应匹配用途")
        this._Expect(problems, KnowledgeQuery.Filter(items, "", "", "", true).Length = 3, "显式包含停用错误")
        this._Expect(problems, KnowledgeQuery.Filter(items, "", "", "", true, true).Length = 4, "显式包含隐藏错误")
        values := KnowledgeQuery.ClassificationValues(items)
        this._Expect(problems, values["domains"].Length = 2 && values["kinds"].Length = 2, "分类清单应排除停用与隐藏")

        now := "2026-12-13T12:00:00"
        events := [
            Map("time", "2026-12-13T10:00:00", "itemKey", "general", "action", "copy_body"),
            Map("time", "2026-11-14T09:00:00", "itemKey", "general", "action", "copy_reference"),
            Map("time", "2025-12-20T09:00:00", "itemKey", "general", "action", "copy_body"),
            Map("time", "2026-12-13T11:00:00", "itemKey", "skill", "action", "copy_reference")
        ]
        stats := KnowledgeCopyStats.Calculate(events, now)
        generalStats := KnowledgeCopyStats.ForKey(stats, "general")
        this._Expect(problems, generalStats["totalCopies"] = 3, "累计复制统计错误")
        this._Expect(problems, generalStats["copiesLast30Days"] = 2, "近30天应包含第29天")
        this._Expect(problems, generalStats["copiesLastYear"] = 3, "近一年统计错误")
        this._Expect(problems, generalStats["lastCopiedAt"] = "2026-12-13T10:00:00", "最近复制时间错误")
        this._Expect(problems, KnowledgeCopyStats.ForKey(stats, "missing")["totalCopies"] = 0, "无记录条目应返回零")

        boundaryEvents := [Map("time", "2026-11-13T23:59:59", "itemKey", "general", "action", "copy_body")]
        boundary := KnowledgeCopyStats.Calculate(boundaryEvents, now)
        this._Expect(problems, boundary["general"]["copiesLast30Days"] = 0, "第30天前不应计入近30天")

        invalidRejected := false
        try {
            KnowledgeCopyStats.Calculate([Map("time", "bad", "itemKey", "general", "action", "copy_body")], now)
        } catch {
            invalidRejected := true
        }
        this._Expect(problems, invalidRejected, "无效时间必须报错")

        try {
            search := KnowledgeReadService.Search("成本")
            this._Expect(problems, search["count"] = 1 && search["items"][1]["key"] = "theme_cost_query", "只读服务组合检索错误")
            expectedDisabled := Map()
            for item in KnowledgeRepository.ListItems() {
                if !item.Hidden && item.Status = "disabled" {
                    expectedDisabled[item.Key] := true
                }
            }
            disabled := KnowledgeReadService.Search("", "", "", "disabled")
            this._Expect(problems, disabled["count"] = expectedDisabled.Count, "停用查询条数错误")
            for row in disabled["items"] {
                this._Expect(problems, row["status"] = "disabled" && expectedDisabled.Has(row["key"]), "停用查询返回异常条目：" row["key"])
                if expectedDisabled.Has(row["key"]) {
                    expectedDisabled.Delete(row["key"])
                }
            }
            this._Expect(problems, expectedDisabled.Count = 0, "停用查询遗漏条目")
            show := KnowledgeReadService.Show("report")
            this._Expect(problems, show["body"] = KnowledgeRepository.RenderBody("report"), "只读服务正文渲染不一致")
            reference := KnowledgeReadService.Reference("report")
            this._Expect(problems, reference["text"] = KnowledgeReferenceCopy.Build("report"), "只读服务引用与人工复制不一致")
            classifications := KnowledgeReadService.Classifications()
            this._Expect(problems, classifications["itemCount"] = KnowledgeQuery.Filter(KnowledgeRepository.ListItems()).Length, "分类清单知识数错误")
            unknownRejected := false
            try {
                KnowledgeReadService.Show("missing_knowledge")
            } catch {
                unknownRejected := true
            }
            this._Expect(problems, unknownRejected, "未知知识必须明确报错")
        } catch as e {
            problems.Push("只读服务自测异常 / " e.Message)
        }
        return problems
    }

    static _CheckBodyCopy(problems) {
        first := {Id: "a", Name: "甲", HasBody: true, Body: "# 原文`n- A"}
        second := {Id: "b", Name: "", HasBody: true, Body: "B"}
        refs := [first, second]
        body := "见{{ref:b}}，按{{ref:a}}，再见{{ref:b}}。"
        expected := "见文末细则 1《b》，按文末细则 2《甲》，再见文末细则 1《b》。"
            . "`n`n---`n`n**细则 1《b》**`n`nB`n`n---`n`n**细则 2《甲》**`n`n# 原文`n- A"
        this._Expect(problems, KnowledgeBodyCopy.Compose("test", body, refs) == expected, "正文细则顺序、去重或排版错误")
        this._Expect(problems, KnowledgeBodyCopy.Compose("test", "原文", refs) == "原文", "正文不应附加未引用细则")
        for invalid in [[], [{Id: "a", HasBody: false}], [{Id: "a", HasBody: true, Body: "`n "}]] {
            rejected := false
            try {
                KnowledgeBodyCopy.Compose("test", "{{ref:a}}", invalid)
            } catch as e {
                rejected := InStr(e.Message, "test/a")
            }
            this._Expect(problems, rejected, "引用不存在、缺文件或细则为空时应指出 test/a")
        }
    }

    static _Expect(problems, condition, message) {
        if !condition {
            problems.Push("行为自测 / " message)
        }
    }
}
