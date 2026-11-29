Option Explicit

Dim shell
Dim scriptDir
Dim command

Set shell = CreateObject("WScript.Shell")
scriptDir = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
command = "powershell.exe -NoLogo -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & scriptDir & "\CodexMonitorGui.ps1"""
If WScript.Arguments.Named.Exists("tray") Then command = command & " -StartInTray"

' 0 = hidden window, False = do not wait
shell.Run command, 0, False
