# Opens the three demo terminals. Usage: powershell -File firmware/demo.ps1 [COM16]
param([string]$Port = "COM16")
foreach ($role in "screen", "board", "input") {
  Start-Process powershell -ArgumentList "-NoExit", "-Command", "`$Host.UI.RawUI.WindowTitle = '$role'; python -u '$PSScriptRoot\demo.py' $role $Port"
}
