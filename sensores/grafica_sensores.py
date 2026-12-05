# /// script
# requires-python = ">=3.10"
# dependencies = ["pandas", "matplotlib"]
# ///
"""Gráfica de voltajes, consumo y temperaturas a partir de los CSV de registrar_sensores.ps1.

Marca en rojo los huecos del registro (apagones, cuelgues o suspensión) para ver qué pasaba justo antes.

  uv run --script grafica_sensores.py                          # el día de hoy
  uv run --script grafica_sensores.py 2026-12-05 --desde 02:00 --hasta 04:00
  uv run --script grafica_sensores.py 2026-12-05 --huecos      # solo lista los huecos y las últimas lecturas
"""

import argparse
import re
from datetime import date, datetime
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd

CARPETA = Path(__file__).resolve().parent.parent / "monitoreo" / "sensores"
HUECO_S = 30  # más de esto sin lecturas = la PC estuvo apagada, colgada o suspendida

CPU_GPU = r"Ryzen|Intel|Core\(TM\)|Radeon|NVIDIA|GeForce"
# (título, tipo de sensor, regex que debe cumplir la columna, regex que la excluye)
PANELES = [
    ("Voltajes de la tarjeta madre (V) — los 'Voltage #n' son entradas sin escalar del chip",
     r"\[Voltage\]", r".", CPU_GPU),
    ("Voltaje de núcleo CPU / GPU (V)", r"\[Voltage\]", CPU_GPU, r"^$"),
    ("Consumo (W)", r"\[Power\]", r"Package|CPU PPT|GPU Package", r"^$"),
    ("Temperatura (°C)", r"\[Temperature\]", r".", r"Limit|Resolution|Temperature #"),
    ("Carga (%)", r"\[Load\]", r"CPU Total|GPU Core", r"^$"),
]


def cargar(dia: date) -> pd.DataFrame:
    archivos = sorted(CARPETA.glob(f"sensores_{dia:%Y%m%d}*.csv"))
    if not archivos:
        raise SystemExit(f"No hay registros de {dia} en {CARPETA}")
    df = pd.concat([pd.read_csv(f, parse_dates=["Fecha"]) for f in archivos], ignore_index=True)
    return df.sort_values("Fecha").set_index("Fecha")


def huecos(df: pd.DataFrame) -> list[tuple[pd.Timestamp, pd.Timestamp]]:
    t = df.index.to_series()
    d = t.diff().dt.total_seconds()
    return [(t.iloc[i - 1], t.iloc[i]) for i in range(1, len(t)) if d.iloc[i] > HUECO_S]


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("dia", nargs="?", default=date.today().isoformat())
    p.add_argument("--desde")
    p.add_argument("--hasta")
    p.add_argument("--huecos", action="store_true")
    a = p.parse_args()
    dia = date.fromisoformat(a.dia)
    df = cargar(dia)
    if a.desde:
        df = df[df.index >= datetime.combine(dia, datetime.strptime(a.desde, "%H:%M").time())]
    if a.hasta:
        df = df[df.index <= datetime.combine(dia, datetime.strptime(a.hasta, "%H:%M").time())]

    hs = huecos(df)
    for ini, fin in hs:
        print(f"Hueco: {ini:%H:%M:%S} -> {fin:%H:%M:%S} ({(fin - ini).total_seconds() / 60:.1f} min). Últimas lecturas:")
        volt = df.loc[:ini].tail(6).filter(regex=r"\[(Voltage|Power|Temperature)\]")
        print(volt.T.to_string(max_colwidth=60), "\n")
    if a.huecos:
        return

    paneles = []
    for titulo, tipo, incluye, excluye in PANELES:
        cols = [c for c in df.columns if re.search(tipo, c) and re.search(incluye, c) and not re.search(excluye, c)
                and df[c].notna().any() and df[c].max() > 0]
        if cols:
            paneles.append((titulo, cols))
    fig, ejes = plt.subplots(len(paneles), 1, figsize=(14, 3.2 * len(paneles)), sharex=True)
    ejes = [ejes] if len(paneles) == 1 else ejes
    for ax, (titulo, cols) in zip(ejes, paneles):
        for c in cols:
            ax.plot(df.index, df[c], lw=0.8, label=c.split("[")[0].strip())
        for ini, fin in hs:
            ax.axvspan(ini, fin, color="red", alpha=0.15)
            ax.axvline(ini, color="red", lw=1)
        ax.set_title(titulo, loc="left", fontsize=10)
        ax.grid(alpha=0.3)
        ax.legend(fontsize=7, loc="upper left", ncol=3)
    fig.autofmt_xdate()
    fig.tight_layout()
    salida = CARPETA / f"grafica_{dia:%Y%m%d}{'_' + a.desde.replace(':', '') if a.desde else ''}.png"
    fig.savefig(salida, dpi=110)
    print(f"Gráfica: {salida}")


if __name__ == "__main__":
    main()
