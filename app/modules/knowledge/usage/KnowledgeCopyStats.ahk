#Requires AutoHotkey v2.0

class KnowledgeCopyStats {
    static Zero() {
        return Map(
            "totalCopies", 0,
            "copiesLast30Days", 0,
            "copiesLastYear", 0,
            "lastCopiedAt", ""
        )
    }

    static Calculate(events, now := "") {
        nowText := now != "" ? now : FormatTime(, "yyyy-MM-ddTHH:mm:ss")
        nowValue := this._ParseTime(nowText)
        today := FormatTime(nowValue, "yyyyMMdd") "000000"
        last30Start := DateAdd(today, -29, "Days")
        lastYearStart := DateAdd(today, -364, "Days")
        stats := Map()

        for event in events {
            key := String(event["itemKey"])
            copiedAt := String(event["time"])
            eventValue := this._ParseTime(copiedAt)
            if !stats.Has(key) {
                stats[key] := this.Zero()
            }
            current := stats[key]
            current["totalCopies"] += 1
            if (eventValue >= last30Start && eventValue <= nowValue) {
                current["copiesLast30Days"] += 1
            }
            if (eventValue >= lastYearStart && eventValue <= nowValue) {
                current["copiesLastYear"] += 1
            }
            if (current["lastCopiedAt"] = "" || StrCompare(copiedAt, current["lastCopiedAt"], false) > 0) {
                current["lastCopiedAt"] := copiedAt
            }
        }
        return stats
    }

    static ForKey(stats, key) {
        return stats.Has(key) ? stats[key] : this.Zero()
    }

    static _ParseTime(value) {
        if !RegExMatch(value, "^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$") {
            throw Error("复制时间格式无效：" value)
        }
        parsed := SubStr(value, 1, 4) SubStr(value, 6, 2) SubStr(value, 9, 2)
            . SubStr(value, 12, 2) SubStr(value, 15, 2) SubStr(value, 18, 2)
        if FormatTime(parsed, "yyyy-MM-ddTHH:mm:ss") != value {
            throw Error("复制时间无效：" value)
        }
        return parsed
    }
}
