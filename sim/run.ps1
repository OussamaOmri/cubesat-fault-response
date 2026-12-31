# Runs every testbench with GHDL (Windows twin of run.sh).
Set-Location (Split-Path $PSScriptRoot -Parent)
if (-not (Test-Path sim/telem_replay.txt)) { Copy-Item sim/fixtures/* sim/ }
New-Item -ItemType Directory -Force sim/work | Out-Null
$opt = "--std=08", "--workdir=sim/work"
ghdl -i @opt (Get-ChildItem rtl/*.vhd, tb/*.vhd | ForEach-Object { "$($_.Directory.Name)/$($_.Name)" })
if ($LASTEXITCODE) { exit 2 }
$failed = 0
foreach ($tb in (Get-ChildItem tb/tb_*.vhd).BaseName) {
  ghdl -m @opt $tb | Out-Null
  $out = cmd /c "ghdl -r --std=08 --workdir=sim/work $tb --assert-level=error 2>&1" | Out-String
  if ($out -match 'TB_PASS') { "PASS $tb" } else { "FAIL $tb"; $out; $failed = 1 }
}
exit $failed
