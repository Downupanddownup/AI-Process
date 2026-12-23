#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
#Include %A_ScriptDir%\..\..\..\lib\JSON.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\validation\KnowledgeValidator.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\maintenance\KnowledgeChange.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\definition\KnowledgeItem.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\definition\KnowledgeReference.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\repository\KnowledgeRepository.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\maintenance\KnowledgeMaintenanceLog.ahk
#Include %A_ScriptDir%\..\..\..\modules\knowledge\maintenance\KnowledgeMaintenance.ahk
#Include %A_ScriptDir%\..\_shared\KnowledgeCli.ahk
#Include %A_ScriptDir%\..\_shared\KnowledgeWriteCli.ahk
if !A_Args.Length
    ExitApp(1)
operation := A_Args.RemoveAt(1)
global OutPath := KnowledgeCli.OutPath("", operation ".txt")
OnError((error, mode) => KnowledgeCli.Fail(OutPath, "脚本异常（第 " error.Line " 行）：" error.Message))
KnowledgeWriteCli.Run(operation)
