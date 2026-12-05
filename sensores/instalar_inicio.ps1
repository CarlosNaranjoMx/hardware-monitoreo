<#
Deja registrar_sensores.ps1 corriendo siempre desde que arranca Windows (antes de iniciar sesión).

Ejecutar UNA vez como administrador:
  powershell -NoProfile -ExecutionPolicy Bypass -File instalar_inicio.ps1            # instalar
  powershell -NoProfile -ExecutionPolicy Bypass -File instalar_inicio.ps1 -Quitar    # desinstalar

- Instala el driver PawnIO (viene dentro de LibreHardwareMonitor.exe) si falta: sin él no se leen
  los voltajes de la tarjeta madre.
- Crea la tarea programada "Registro de sensores (hardware)" como SYSTEM, al inicio, que se reinicia sola si falla.
#>
param([switch]$Quitar)
$ErrorActionPreference = "Stop"
$tarea = "Registro de sensores (hardware)"

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw "Hay que ejecutarlo como administrador." }

if ($Quitar) {
    Stop-ScheduledTask -TaskName $tarea -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $tarea -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "Tarea quitada."
    exit 0
}

$script = Join-Path $PSScriptRoot "registrar_sensores.ps1"
$exe = Join-Path $PSScriptRoot "..\LibreHardwareMonitor_exe\LibreHardwareMonitor.exe" | Resolve-Path

# PawnIO
if (-not (Get-Service PawnIO -ErrorAction SilentlyContinue)) {
    Write-Host "Instalando el driver PawnIO..."
    $setup = Join-Path $env:TEMP "PawnIO_setup.exe"
    $asm = [Reflection.Assembly]::LoadFile($exe)
    $res = $asm.GetManifestResourceStream("LibreHardwareMonitor.Resources.PawnIO_setup.exe")
    $out = [IO.File]::Create($setup); $res.CopyTo($out); $out.Close(); $res.Close()
    Start-Process $setup -ArgumentList "-install" -Wait
    Remove-Item $setup -Force -ErrorAction SilentlyContinue
}

$accion = New-ScheduledTaskAction -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`"" -WorkingDirectory $PSScriptRoot
$disparador = New-ScheduledTaskTrigger -AtStartup
$principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$ajustes = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
    -MultipleInstances IgnoreNew -StartWhenAvailable
Register-ScheduledTask -TaskName $tarea -Action $accion -Trigger $disparador -Principal $principal `
    -Settings $ajustes -Force | Out-Null
Start-ScheduledTask -TaskName $tarea
Write-Host "Listo: '$tarea' corre ahora y en cada arranque."
