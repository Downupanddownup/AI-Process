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
