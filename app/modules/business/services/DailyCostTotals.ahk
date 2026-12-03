#Requires AutoHotkey v2.0

; DailyCostTotals.ahk
; 按天合计：把一批主题在区间内的按天桶合并成"每天一行"。
; 只读、不写盘；桶来自 ThemePeriodCost（期内口径，按轮次发送日归日），本文件不做第二次归期。
;
; 与 ThemePeriodCost 的分工：那边给"一个主题按天"，这边给"一批主题按天"。
; 不带 Theme 前缀是刻意的——它跨主题合并，带 Theme 会暗示"单个主题"。

class DailyCostTotals {

    ; roots: 主题路径数组；返回按日期升序的行数组。
    ; 行键：day / cog / ai / totalSec / rd / re / rr / ru / rounds / hc / ac。
    static Build(roots, startDay, endDay) {
        byDay := Map()

        for rootPath in roots {
            days := ThemePeriodCost.PeriodDays(rootPath, startDay, endDay)
            if (!IsObject(days)) {
                continue
            }
            for day, bucket in days {
                if (!byDay.Has(day)) {
                    byDay[day] := Map("day", day
                        , "cog", 0, "ai", 0
                        , "rd", 0, "re", 0, "rr", 0, "ru", 0
                        , "hc", 0, "ac", 0)
                }
                target := byDay[day]
                target["cog"] += bucket["cog"]
                target["ai"] += bucket["ai"]
                target["rd"] += bucket["rd"]
                target["re"] += bucket["re"]
                target["rr"] += bucket["rr"]
                target["ru"] += bucket["ru"]
                target["hc"] += bucket["hc"]
                target["ac"] += bucket["ac"]
            }
        }

        rows := []
        for day, bucket in byDay {
            bucket["totalSec"] := bucket["cog"] + bucket["ai"]
            bucket["rounds"] := bucket["rd"] + bucket["re"] + bucket["rr"] + bucket["ru"]
            rows.Push(bucket)
        }

        DailyCostTotals.SortByDay(rows)
        return rows
    }

    ; 日期是 yyyy-MM-dd，字符串序即时间序
    static SortByDay(rows) {
        count := rows.Length
        if (count < 2) {
            return
        }
        Loop count - 1 {
            position := A_Index + 1
            item := rows[position]
            cursor := position - 1
            while (cursor >= 1 && StrCompare(rows[cursor]["day"], item["day"]) > 0) {
                rows[cursor + 1] := rows[cursor]
                cursor -= 1
            }
            rows[cursor + 1] := item
        }
    }
}
