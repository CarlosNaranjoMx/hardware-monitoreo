# hardware-monitoreo

This repository contains a small hardware monitoring utility extracted from the current workspace.

Included files:

- `nvidia_monitor.ps1`: a PowerShell script that captures NVIDIA GPU status and retains log files.
- `graficas.py`: a Python script that reads NVIDIA log files, generates plots, and exports CSV data.

## Usage

1. Run `nvidia_monitor.ps1` on a Windows machine with NVIDIA drivers installed.
2. Use `graficas.py` to parse generated `03_nvidia_*.txt` logs and create charts.

## Registro de sensores (voltajes, consumo, temperaturas)

`sensores/` deja un registro continuo, desde que arranca Windows, para diagnosticar apagones o cuelgues
durante las sesiones largas de IA (renders, ComfyUI, LM Studio).

- `sensores/registrar_sensores.ps1`: cada 30 s lee con `LibreHardwareMonitorLib.dll` (de `LibreHardwareMonitor_exe/`)
  voltajes de la tarjeta madre y del CPU/GPU, consumo en W, temperaturas, ventiladores y carga. Escribe un CSV por
  día en `monitoreo/sensores/sensores_AAAAMMDD.csv` directo al disco (write-through), así que si la PC se apaga de
  golpe quedan las lecturas hasta el último momento. Borra los CSV de más de 30 días.
- `sensores/instalar_inicio.ps1` (como administrador, una vez): instala el driver PawnIO que trae
  LibreHardwareMonitor (necesario para los voltajes de la tarjeta madre) y crea la tarea
  "Registro de sensores (hardware)" que corre como SYSTEM al iniciar. `-Quitar` la elimina.
- `sensores/grafica_sensores.py`: gráfica del día con los huecos del registro marcados en rojo; con `--huecos`
  lista cada hueco con las últimas lecturas antes de él.

```powershell
uv run --script sensores\grafica_sensores.py 2026-12-05 --desde 02:00 --hasta 04:00
uv run --script sensores\grafica_sensores.py 2026-12-05 --huecos
```

Placa: ASUS ROG STRIX B650E-F GAMING WIFI (Nuvoton NCT6799D). LibreHardwareMonitor no trae su configuración, así
que el registrador agrega `+5V` (`Voltage #2` x5) y `+12V` (`Voltage #5` x12) con los divisores de las ASUS AM5
hermanas (ROG STRIX X670E, PRIME B650). Si se edita `registrar_sensores.ps1`, la tarea lo recarga sola en ~1 min.
No mide el voltaje del enchufe: para eso hace falta un no-break con USB o un medidor.

## Notes

This repository was created from the current workspace using GitHub MCP.
