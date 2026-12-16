#Requires AutoHotkey v2.0

Sha256Utf8(text) {
    buf := Buffer(StrPut(text, "UTF-8"))
    StrPut(text, buf, "UTF-8")
    digest := Buffer(32)
    if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &provider := 0, "Str", "SHA256", "Ptr", 0, "UInt", 0)
        throw Error("无法初始化 SHA256")
    try {
        if DllCall("bcrypt\BCryptHash", "Ptr", provider, "Ptr", 0, "UInt", 0, "Ptr", buf, "UInt", buf.Size-1, "Ptr", digest, "UInt", 32)
            throw Error("无法计算 SHA256")
    } finally DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", provider, "UInt", 0)
    hex := ""
    loop 32
        hex .= Format("{:02x}", NumGet(digest, A_Index-1, "UChar"))
    return hex
}
