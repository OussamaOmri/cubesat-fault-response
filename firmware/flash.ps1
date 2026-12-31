# Usage: powershell -File flash.ps1   (writes the program to the board and restarts it)
. "$PSScriptRoot\tools.ps1"
Set-Location $PSScriptRoot
& $prog -c port=SWD -w build/brain.elf -v -rst
if ($LASTEXITCODE) { Write-Host "FLASH FAILED"; exit 1 }
