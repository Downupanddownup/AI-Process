#Requires AutoHotkey v2.0

class KnowledgeQuery {
    static Filter(items, keyword := "", domain := "", kind := "", includeDisabled := false, includeHidden := false) {
        keyword := StrLower(Trim(keyword))
        results := []
        for item in items {
            if (!includeHidden && item.Hidden) {
                continue
            }
            if (!includeDisabled && item.Status != "enabled") {
                continue
            }
            if (domain != "" && item.Domain != domain) {
                continue
            }
            if (kind != "" && item.Kind != kind) {
                continue
            }
            if (keyword != "") {
                searchable := StrLower(item.Name "`n" item.Purpose)
                if !InStr(searchable, keyword) {
                    continue
                }
            }
            results.Push(item)
        }
        return results
    }

    ; F5 专用。只认实际生效的内容变化，启停、复制和失败操作不计入。
    static ContentUpdateTimes(events) {
        times := Map()
        for event in events {
            if event["result"] != "applied"
                continue
            switch event["operation"] {
                case "create", "update", "update_meta", "remove_maintenance",
                    "create_reference", "update_reference", "delete_reference":
                    stamp := event["time"]
                default:
                    continue
            }
            for key in event["keys"] {
                if StrCompare(stamp, times.Get(key, "")) > 0
                    times[key] := stamp
            }
        }
        return times
    }

    ; 仅对筛选后的数组排序，保留仓库和 CLI 的原顺序。
    static SortForPanel(items, stats, times) {
        for index, item in items {
            pos := index
            while pos > 1 && this._PanelCompare(item, items[pos - 1], stats, times) < 0 {
                items[pos] := items[pos - 1]
                pos--
            }
            items[pos] := item
        }
    }

    static _PanelCompare(a, b, stats, times) {
        countA := stats.Has(a.Key) ? stats[a.Key]["copiesLast30Days"] : 0
        countB := stats.Has(b.Key) ? stats[b.Key]["copiesLast30Days"] : 0
        if countA != countB
            return countB - countA
        byTime := StrCompare(times.Get(b.Key, ""), times.Get(a.Key, ""))
        if byTime
            return byTime
        byName := StrCompare(a.Name, b.Name, false)
        return byName ? byName : StrCompare(a.Key, b.Key, true)
    }

    static ClassificationValues(items) {
        values := Map("domains", [], "kinds", [])
        for item in items {
            if (item.Hidden || item.Status != "enabled") {
                continue
            }
            this._AddUnique(values["domains"], item.Domain)
            this._AddUnique(values["kinds"], item.Kind)
        }
        this._Sort(values["domains"])
        this._Sort(values["kinds"])
        return values
    }

    static _AddUnique(values, value) {
        if value = "" {
            return
        }
        for existing in values {
            if existing = value {
                return
            }
        }
        values.Push(value)
    }

    static _Sort(values) {
        index := 2
        while index <= values.Length {
            value := values[index]
            position := index - 1
            while position >= 1 && StrCompare(values[position], value, false) > 0 {
                values[position + 1] := values[position]
                position--
            }
            values[position + 1] := value
            index++
        }
    }
}
