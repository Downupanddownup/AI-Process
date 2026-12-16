#Requires AutoHotkey v2.0

class ThemeStatsReader {
    static Read(dir, &reason := unset) {
        path := dir "\" DomainConventions.DataDir "\stats.json"
        reason := ""
        try raw := FileRead(path, "UTF-8")
        catch OSError as e {
            reason := (e.Number = 2 || e.Number = 3) ? "missing" : "unreadable"
            return ""
        }
        try {
            stats := JSON.Load(raw)
            if stats is Map
                return stats
        }
        reason := "invalid"
        return ""
    }
}
