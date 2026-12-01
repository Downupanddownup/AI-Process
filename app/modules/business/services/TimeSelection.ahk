#Requires AutoHotkey v2.0

; TimeSelection.ahk
; "当前选择的时间范围"的唯一持有者：档位、偏移页数、自定义区间都在它里面。
; 对外只暴露动作（SelectPreset / ShiftBack / ShiftForward / Reset / SetCustomRange）
; 与派生值（Range / Preset / CanShiftBack / CanShiftForward）。
; 窗口不再直接改任何时间状态——状态只有这一个入口，也就不会再"忘了复位"。
;
; 与 TimeRange 的分工：TimeRange 是无状态算法（档位+偏移 → 起止日期），本类只记状态。

class TimeSelection {

    __New() {
        this.PresetName := "全部"
        this.ShiftCount := 0
        this.CustomStart := ""
        this.CustomEnd := ""
        this.CustomEndIsNow := true
    }

    ; 选档位：偏移必归零（这是对象内部行为，外部无法绕过）
    SelectPreset(name) {
        this.PresetName := name
        this.ShiftCount := 0
    }

    ShiftBack() {
        this.ShiftCount -= 1
    }

    ShiftForward() {
        this.ShiftCount += 1
    }

    Reset() {
        this.ShiftCount := 0
    }

    SetCustomRange(start, end, endIsNow) {
        this.PresetName := "自定义"
        this.ShiftCount := 0
        this.CustomStart := start
        this.CustomEnd := end
        this.CustomEndIsNow := endIsNow
    }

    Preset() {
        return this.PresetName
    }

    Range() {
        return TimeRange.Resolve(this.PresetName, this.ShiftCount, this.CustomStart, this.CustomEnd, this.CustomEndIsNow)
    }

    ; 能否往前翻：区间整体仍覆盖到最早数据之后
    CanShiftBack(minDay) {
        if (TimeRange.UnitOf(this.PresetName) = "") {
            return false
        }
        candidate := TimeRange.Resolve(this.PresetName, this.ShiftCount - 1, this.CustomStart, this.CustomEnd, this.CustomEndIsNow)
        return (minDay = "" || StrCompare(candidate["endDate"], minDay) >= 0)
    }

    ; 只能往回翻，不翻未来
    CanShiftForward() {
        return TimeRange.UnitOf(this.PresetName) != "" && this.ShiftCount < 0
    }
}
