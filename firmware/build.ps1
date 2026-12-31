# Usage: powershell -File build.ps1
. "$PSScriptRoot\tools.ps1"
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force build | Out-Null
$srcs = "startup.c", "main.c", "../brain/features.c", "../brain/model_gbt.c", "../brain/frame.c"
& $gcc -mcpu=cortex-m3 -mthumb -Os -g -Wall -Wextra -ffreestanding -I ../brain -ffunction-sections -fdata-sections `
  -T link.ld "-Wl,--gc-sections" -nostartfiles "--specs=nano.specs" "--specs=nosys.specs" -o build/brain.elf @srcs -lm
if ($LASTEXITCODE) { Write-Host "BUILD FAILED"; exit 1 }
& "$bin\arm-none-eabi-size.exe" build/brain.elf
