<#
Registra voltajes, consumo (W), temperaturas y ventiladores cada 30 segundos en un CSV por día.

Usa LibreHardwareMonitorLib.dll (la de LibreHardwareMonitor_exe). Cada línea se escribe directo al disco
(WriteThrough + Flush), así que si la PC se apaga de golpe el CSV conserva hasta la última lectura: el hueco
en la columna Fecha marca el momento del apagón.

Necesita administrador (y el driver PawnIO) para leer los voltajes de la tarjeta madre (+12V, +5V, +3.3V, Vcore).
Sin eso solo salen los sensores de la GPU y parte del CPU.

  powershell -NoProfile -ExecutionPolicy Bypass -File registrar_sensores.ps1 [-Intervalo 30] [-Dias 30]
#>
param(
    [int]$Intervalo = 30,
    [int]$Dias = 30,
    [string]$Dll = (Join-Path $PSScriptRoot "..\LibreHardwareMonitor_exe\LibreHardwareMonitorLib.dll"),
    [string]$Salida = (Join-Path $PSScriptRoot "..\monitoreo\sensores")
)
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Salida | Out-Null
$eventos = Join-Path $Salida "eventos.log"
function Escribir-Evento($texto) {
    Add-Content -Path $eventos -Value ("[{0:yyyy-MM-dd HH:mm:ss}] {1}" -f (Get-Date), $texto) -Encoding UTF8
}

# una sola instancia
$mutex = New-Object System.Threading.Mutex($false, "Global\RegistrarSensoresHardware")
if (-not $mutex.WaitOne(0)) { exit 0 }

Add-Type -Path (Resolve-Path $Dll)
$pc = New-Object LibreHardwareMonitor.Hardware.Computer
$pc.IsCpuEnabled = $true
$pc.IsGpuEnabled = $true
$pc.IsMotherboardEnabled = $true
$pc.IsMemoryEnabled = $true
$pc.IsPsuEnabled = $true
$pc.Open()

$tipos = @("Voltage", "Power", "Temperature", "Fan", "Load", "Clock")
function Leer-Sensores {
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($h in $pc.Hardware) {
        $h.Update()
        foreach ($s in $h.SubHardware) { $s.Update() }
        $todos = @($h.Sensors) + @($h.SubHardware | ForEach-Object { $_.Sensors })
        foreach ($s in $todos) {
            $t = "$($s.SensorType)"
            if ($tipos -notcontains $t) { continue }
            if ($s.Name -match "^Core #\d+") { continue }  # por núcleo no aporta para esto
            # de carga y reloj solo los totales, para no llenar el CSV con cada núcleo
            if ($t -in "Load", "Clock" -and $s.Name -notmatch "Total|Core$|Package|Memory$|GPU Core") { continue }
            $lista.Add([pscustomobject]@{ Columna = "$($s.Hardware.Name) | $($s.Name) [$t]"; Valor = $s.Value })
            # LibreHardwareMonitor no trae la configuración de esta placa: deja +5V y +12V sin escalar.
            # Divisores de las ASUS AM5 con NCT6799D (ROG STRIX X670E, PRIME B650): #2 x5 y #5 x12.
            if ($script:escala -and $s.Hardware.Name -match "NCT6799D" -and $script:escala.ContainsKey($s.Name) -and
                $null -ne $s.Value) {
                $e = $script:escala[$s.Name]
                $lista.Add([pscustomobject]@{ Columna = "$($s.Hardware.Name) | $($e[0]) [Voltage]"; Valor = $s.Value * $e[1] })
            }
        }
    }
    $lista
}

$placa = (Get-CimInstance Win32_BaseBoard).Product
$script:escala = $null
if ($placa -match "B650E-F|X670E|B650") { $script:escala = @{ "Voltage #2" = @("+5V", 5); "Voltage #5" = @("+12V", 12) } }

# si se edita este script, termina con error para que la tarea lo reinicie (1 min) con el código nuevo
$version = (Get-Item $PSCommandPath).LastWriteTime

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
Escribir-Evento "Inicio (admin=$admin, cada $Intervalo s, placa: $placa)."

$columnas = $null
$dia = $null
$fs = $null
$sw = $null
try {
    while ($true) {
        $ahora = Get-Date
        $lecturas = Leer-Sensores
        if ($null -eq $columnas) {
            $columnas = @($lecturas | ForEach-Object { $_.Columna })
            Escribir-Evento ("{0} sensores; voltajes: {1}" -f $columnas.Count,
                (($columnas | Where-Object { $_ -match "\[Voltage\]" }).Count))
        }
        # archivo nuevo cada día (o si cambian los sensores, p. ej. tras instalar PawnIO)
        $nombre = "sensores_{0:yyyyMMdd}.csv" -f $ahora
        if ($dia -ne $nombre) {
            if ($sw) { $sw.Dispose() }
            $ruta = Join-Path $Salida $nombre
            $nuevo = -not (Test-Path $ruta)
            if (-not $nuevo) {
                $cab = (Get-Content $ruta -TotalCount 1 -Encoding UTF8)
                $esperada = "Fecha," + (($columnas | ForEach-Object { '"' + $_ + '"' }) -join ",")
                if ($cab -ne $esperada) {
                    $ruta = Join-Path $Salida ("sensores_{0:yyyyMMdd_HHmmss}.csv" -f $ahora)
                    $nuevo = $true
                }
            }
            $fs = New-Object System.IO.FileStream($ruta, [IO.FileMode]::Append, [IO.FileAccess]::Write,
                [IO.FileShare]::ReadWrite, 4096, [IO.FileOptions]::WriteThrough)
            $sw = New-Object System.IO.StreamWriter($fs, (New-Object System.Text.UTF8Encoding($false)))
            if ($nuevo) {
                $sw.WriteLine("Fecha," + (($columnas | ForEach-Object { '"' + $_ + '"' }) -join ","))
            }
            $dia = $nombre
            # limpieza de archivos viejos
            Get-ChildItem $Salida -Filter "sensores_*.csv" |
                Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$Dias) } | Remove-Item -Force
        }
        $valores = @{}
        foreach ($l in $lecturas) { $valores[$l.Columna] = $l.Valor }
        $fila = foreach ($c in $columnas) {
            $v = $valores[$c]
            if ($null -eq $v) { "" } else { ([double]$v).ToString("0.###", [Globalization.CultureInfo]::InvariantCulture) }
        }
        $sw.WriteLine(("{0:yyyy-MM-dd HH:mm:ss}," -f $ahora) + ($fila -join ","))
        $sw.Flush()
        $fs.Flush($true)
        $espera = $Intervalo * 1000 - ((Get-Date) - $ahora).TotalMilliseconds
        if ($espera -gt 0) { Start-Sleep -Milliseconds $espera }
        if ((Get-Item $PSCommandPath).LastWriteTime -ne $version) { throw "el script cambió: se reinicia" }
    }
} catch {
    Escribir-Evento "Error: $($_.Exception.Message)"
    throw
} finally {
    if ($sw) { $sw.Dispose() }
    $pc.Close()
    Escribir-Evento "Fin."
}
