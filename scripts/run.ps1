param([ValidateSet('hardware','software','simulation','program','test')][string]$Action='test')
$ErrorActionPreference='Stop'
$demoRoot=Split-Path $PSScriptRoot -Parent
$toolsRoot='C:\AMDDesignTools\2026.1'
Push-Location $demoRoot
try {
 switch($Action) {
  hardware { & "$toolsRoot\Vivado\bin\vivado.bat" -mode batch -source scripts\build.tcl -log reports\vivado.log -journal reports\vivado.jou }
  simulation { & "$toolsRoot\Vivado\bin\vivado.bat" -mode batch -source scripts\simulate.tcl -log reports\simulation.log -journal reports\simulation.jou }
  software {
   # Vitis 2026.1 on Windows requires a short path without spaces here.
   $mapping=(subst | Where-Object { $_ -match '^U:\\:' } | Out-String)
   if(Test-Path U:\) {
    if($mapping -notmatch [regex]::Escape($demoRoot)) {throw 'U: is bezet. Kies een andere vrije stationsletter en pas DIODE_ROOT aan.'}
   } else {subst U: $demoRoot}
   $env:DIODE_ROOT='U:/'
   $env:PYTHONUNBUFFERED='1'
   & "$toolsRoot\Vitis\bin\vitis.bat" -s U:\scripts\build_software.py 2>&1 | Tee-Object -FilePath reports\software_build.log
   if(-not (Select-String -Path reports\software_build.log -Pattern '^SOFTWARE_BUILD_PASS$' -Quiet)) {throw 'Softwarebouw niet voltooid; zie reports/software_build.log'}
  }
  program {
   if(-not (Get-NetTCPConnection -LocalPort 3121 -State Listen -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath "$toolsRoot\Vivado\bin\hw_server.bat" -WindowStyle Hidden -ArgumentList '-s','tcp::3121'
    for($attempt=0;$attempt -lt 25;$attempt++) {
     if(Get-NetTCPConnection -LocalPort 3121 -State Listen -ErrorAction SilentlyContinue) {break}
     Start-Sleep -Milliseconds 200
    }
   }
   & "$toolsRoot\Vitis\bin\xsdb.bat" scripts\program.tcl 2>&1 | Tee-Object -FilePath reports\program.log
  }
  test { python client.py --test }
 }
 if($LASTEXITCODE -ne 0) {throw "Actie mislukt: exitcode $LASTEXITCODE"}
} finally {Pop-Location}
