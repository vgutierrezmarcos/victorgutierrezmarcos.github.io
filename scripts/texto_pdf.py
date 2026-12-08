#!/usr/bin/env python3
"""Texto de cada página de un PDF con la caja de cada palabra, para buscar dentro del tema en la
app (lupa y Ctrl+F del lector; Víctor, 7/12/2026).

Formato (`<pdf sin .pdf>.texto.json`, junto al PDF):
    {"v": 1, "paginas": [{"t": "palabra palabra …", "c": [x0, y0, x1, y1, …]}, …]}
`t` son las palabras de la página separadas por un espacio, en orden de lectura; `c` lleva cuatro
enteros por palabra (0-10000, proporción del ancho y del alto de la página) en el mismo orden.

    python3 scripts/texto_pdf.py                 # los PDF públicos de la oposición (oposicion/**: temario, organización…)
    python3 scripts/texto_pdf.py --comprobar     # solo dice cuáles faltan o están viejos
    python3 scripts/texto_pdf.py ruta.pdf …      # los que se indiquen

Los de los temas revisados los genera scripts/temario-privado.py al subir el almacén (no están en main).
Cada JSON lleva la huella del PDF («sha»): si el PDF cambia, se rehace.
"""
import hashlib
import json
import sys
from pathlib import Path

import fitz  # PyMuPDF

RAIZ = Path(__file__).resolve().parents[1]


def huella(datos: bytes) -> str:
    return hashlib.sha256(datos).hexdigest()[:16]


def texto_pdf(datos: bytes) -> dict:
    """El índice de texto de un PDF (bytes)."""
    doc = fitz.open(stream=datos, filetype='pdf')
    paginas = []
    for p in doc:
        ancho, alto = p.rect.width or 1, p.rect.height or 1
        palabras, cajas = [], []
        # (x0, y0, x1, y1, palabra, bloque, línea, n.º): en orden de bloque y línea (orden de lectura).
        for x0, y0, x1, y1, w, *_ in sorted(p.get_text('words'), key=lambda q: (q[5], q[6], q[7])):
            w = w.strip()
            if not w:
                continue
            palabras.append(w)
            cajas += [round(max(0, min(1, x0 / ancho)) * 10000), round(max(0, min(1, y0 / alto)) * 10000),
                      round(max(0, min(1, x1 / ancho)) * 10000), round(max(0, min(1, y1 / alto)) * 10000)]
        paginas.append({'t': ' '.join(palabras), 'c': cajas})
    return {'v': 1, 'sha': huella(datos), 'paginas': paginas}


def a_json(indice: dict) -> bytes:
    return json.dumps(indice, ensure_ascii=False, separators=(',', ':')).encode('utf-8')


def ruta_texto(pdf: Path) -> Path:
    return pdf.with_name(pdf.stem + '.texto.json')


def publicos():
    return sorted(p for p in (RAIZ / 'oposicion').rglob('*.pdf') if '/oculto/' not in p.as_posix())


def main():
    comprobar = '--comprobar' in sys.argv
    pdfs = [Path(a).resolve() for a in sys.argv[1:] if not a.startswith('--')] or publicos()
    hechos = faltan = 0
    for pdf in pdfs:
        datos = pdf.read_bytes()
        destino = ruta_texto(pdf)
        if destino.exists():
            try:
                if json.loads(destino.read_text(encoding='utf-8')).get('sha') == huella(datos):
                    continue
            except ValueError:
                pass
        faltan += 1
        if comprobar:
            print('falta o viejo:', pdf.relative_to(RAIZ))
            continue
        destino.write_bytes(a_json(texto_pdf(datos)))
        hechos += 1
        print(f'{destino.relative_to(RAIZ)} ({destino.stat().st_size // 1024} KB)')
    print(f'{hechos} hechos' if not comprobar else f'{faltan} por hacer', f'de {len(pdfs)} PDF')
    if comprobar and faltan:
        sys.exit(1)


if __name__ == '__main__':
    main()
