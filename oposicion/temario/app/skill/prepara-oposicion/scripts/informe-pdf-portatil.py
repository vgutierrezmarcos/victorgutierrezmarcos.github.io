#!/usr/bin/env python3
"""Informe PDF de EconomIA sin red, pandoc ni LaTeX.

    python3 informe-pdf-portatil.py informe.md --oposicion tcee [-o informe.pdf]

Necesita reportlab. Con matplotlib, dibuja las fórmulas compatibles con mathtext;
las demás quedan como texto LaTeX legible. Las imágenes se leen únicamente de
ficheros junto al Markdown (o sus subcarpetas). No se descarga nada.
"""
import argparse
import html
import re
import struct
import sys
import tempfile
from pathlib import Path


PALETAS = {
    'tcee': ('#5F2987', '#4A1F6B', '#B8860B', '#E2EFD9', '#F1EBF6', '#2A2530', '#5E5866', 'Técnico Comercial y Economista del Estado'),
    'dce': ('#7A1F4B', '#234A6B', '#234A6B', '#F7F4EC', '#F4E9EE', '#2B2A28', '#57534B', 'Diplomado Comercial del Estado'),
}
AVISO = ('Este informe lo ha redactado una IA con el temario de victorgutierrezmarcos.es y tus propios datos. '
         'No sustituye a un preparador para la oposición: lo complementa. Contrasta con él lo que te sorprenda y, en caso de duda, manda su criterio.')


def fuentes(pdfmetrics, TTFont, oposicion):
    """Registra una familia TTF local si existe. Las OTF CFF no sirven en ReportLab."""
    candidatas = [
        ('TeX Gyre Pagella', 'texgyrepagella') if oposicion == 'tcee' else ('Latin Modern Roman', 'lmroman10'),
    ]
    carpeta = Path(__file__).resolve().parent
    for nombre, raiz in candidatas:
        for sitio in (carpeta / 'assets' / 'fuentes', carpeta.parent / 'assets' / 'fuentes', Path.cwd() / 'assets' / 'fuentes'):
            regular = sitio / (raiz + '-regular.ttf')
            if regular.exists():
                archivos = [regular, sitio / (raiz + '-bold.ttf'), sitio / (raiz + '-italic.ttf'), sitio / (raiz + '-bolditalic.ttf')]
                if registrar_fuentes(pdfmetrics, TTFont, archivos):
                    return 'EconomIA', nombre
    familias = [
        ('DejaVu Serif', '/usr/share/fonts/truetype/dejavu', 'DejaVuSerif.ttf', 'DejaVuSerif-Bold.ttf', 'DejaVuSerif-Italic.ttf', 'DejaVuSerif-BoldItalic.ttf'),
        ('Liberation Serif', '/usr/share/fonts/truetype/liberation2', 'LiberationSerif-Regular.ttf', 'LiberationSerif-Bold.ttf', 'LiberationSerif-Italic.ttf', 'LiberationSerif-BoldItalic.ttf'),
        ('FreeSerif', '/usr/share/fonts/truetype/freefont', 'FreeSerif.ttf', 'FreeSerifBold.ttf', 'FreeSerifItalic.ttf', 'FreeSerifBoldItalic.ttf'),
        ('DejaVu Serif', '/usr/local/share/fonts', 'DejaVuSerif.ttf', 'DejaVuSerif-Bold.ttf', 'DejaVuSerif-Italic.ttf', 'DejaVuSerif-BoldItalic.ttf'),
    ]
    for nombre, sitio, *ficheros in familias:
        if registrar_fuentes(pdfmetrics, TTFont, [Path(sitio) / f for f in ficheros]):
            return 'EconomIA', nombre + ' (alternativa local)'
    return 'Times-Roman', 'Times (fuente PDF estándar; algunos símbolos pueden no estar disponibles)'


def registrar_fuentes(pdfmetrics, TTFont, ficheros):
    if not ficheros[0].is_file():
        return False
    try:
        nombres = ['EconomIA', 'EconomIA-Bold', 'EconomIA-Italic', 'EconomIA-BoldItalic']
        for nombre, archivo in zip(nombres, ficheros):
            pdfmetrics.registerFont(TTFont(nombre, str(archivo if archivo.is_file() else ficheros[0])))
        pdfmetrics.registerFontFamily('EconomIA', normal=nombres[0], bold=nombres[1], italic=nombres[2], boldItalic=nombres[3])
        return True
    except Exception:
        return False


class Formulas:
    def __init__(self, temporal):
        self.temporal = Path(temporal)
        self.hechas = {}
        self.fallos = 0
        self.math = None
        try:
            import matplotlib
            matplotlib.use('Agg')
            from matplotlib import mathtext
            from matplotlib.font_manager import FontProperties
            self.math = mathtext.math_to_image
            self.prop = FontProperties(size=11)
        except Exception:
            pass

    def imagen(self, formula, ancho_maximo=440):
        if formula not in self.hechas:
            resultado = None
            if self.math:
                archivo = self.temporal / f'formula-{len(self.hechas)}.png'
                try:
                    self.math('$' + formula + '$', str(archivo), prop=self.prop, dpi=180, format='png')
                    with archivo.open('rb') as f:
                        cabecera = f.read(24)
                    ancho, alto = struct.unpack('>II', cabecera[16:24])
                    if ancho and alto:
                        resultado = archivo, ancho * 72 / 180, alto * 72 / 180
                except Exception:
                    pass
            if resultado is None:
                self.fallos += 1
            self.hechas[formula] = resultado
        resultado = self.hechas[formula]
        if resultado is None:
            return None
        archivo, ancho, alto = resultado
        escala = min(1, ancho_maximo / ancho)
        return archivo, ancho * escala, alto * escala

    def inline(self, formula):
        figura = self.imagen(formula, 245)
        if figura:
            archivo, ancho, alto = figura
            return f'<img src="{html.escape(str(archivo), quote=True)}" width="{ancho:.2f}" height="{alto:.2f}" valign="middle"/>'
        return '<font face="Courier" size="9">' + html.escape(formula) + '</font>'


def inline(texto, formulas):
    """Markdown en línea seguro para Paragraph; el HTML aportado es siempre texto."""
    trozos = re.split(r'(`[^`\n]+`|(?<!\\)\$(?!\$)(?:\\.|[^$\n])+?(?<!\\)\$|\[[^\]\n]+\]\(https?://[^\s)]+\))', texto)
    salida = []
    for trozo in trozos:
        if trozo.startswith('`') and trozo.endswith('`') and len(trozo) > 1:
            salida.append('<font face="Courier" size="9">' + html.escape(trozo[1:-1]) + '</font>')
        elif trozo.startswith('$') and trozo.endswith('$') and len(trozo) > 1:
            salida.append(formulas.inline(trozo[1:-1]))
        elif re.fullmatch(r'\[[^\]\n]+\]\(https?://[^\s)]+\)', trozo):
            etiqueta, url = re.match(r'\[([^\]]+)\]\((.+)\)', trozo).groups()
            salida.append(f'<a href="{html.escape(url, quote=True)}" color="#1F5F99">{html.escape(etiqueta)}</a>')
        else:
            seguro = html.escape(trozo).replace('\\$', '$')
            seguro = re.sub(r'\*\*(.+?)\*\*|__(.+?)__', lambda m: '<b>' + (m[1] or m[2]) + '</b>', seguro)
            seguro = re.sub(r'(?<!\w)\*([^*\n]+)\*(?!\w)|(?<!\w)_([^_\n]+)_(?!\w)', lambda m: '<i>' + (m[1] or m[2]) + '</i>', seguro)
            salida.append(seguro)
    return ''.join(salida).replace('\n', '<br/>')


def celdas(linea):
    fila = linea.strip().strip('|')
    return [s.strip().replace('\\|', '|') for s in re.split(r'(?<!\\)\|', fila)]


def separador_tabla(linea):
    return bool(linea.strip()) and '|' in linea and all(re.fullmatch(r':?-{3,}:?', c) for c in celdas(linea))


def bloques(texto):
    """Separa los bloques Markdown del formato de informes sin depender de un parser externo."""
    lineas = texto.splitlines()
    i = 0
    marcas = re.compile(r'^\s*(?:#{1,6}\s|>|[-+*]\s|\d+[.)]\s|```|\$\$|!\[|---\s*$)')
    while i < len(lineas):
        linea = lineas[i]
        if not linea.strip():
            i += 1
            continue
        titulo = re.match(r'^\s*(#{1,6})\s+(.+?)\s*#*\s*$', linea)
        if titulo:
            yield 'titulo', (len(titulo[1]), titulo[2])
        elif linea.strip().startswith('```'):
            j = i + 1
            while j < len(lineas) and not lineas[j].strip().startswith('```'):
                j += 1
            yield 'codigo', '\n'.join(lineas[i + 1:j])
            i = j
        elif linea.strip().startswith('$$'):
            valor = linea.strip()[2:]
            j = i
            if valor.endswith('$$'):
                valor = valor[:-2]
            else:
                partes = [valor]
                j += 1
                while j < len(lineas) and '$$' not in lineas[j]:
                    partes.append(lineas[j])
                    j += 1
                if j < len(lineas):
                    partes.append(lineas[j].split('$$', 1)[0])
                valor = ' '.join(partes)
            yield 'formula', valor.strip()
            i = j
        elif linea.lstrip().startswith('>'):
            j = i
            citas = []
            while j < len(lineas) and lineas[j].lstrip().startswith('>'):
                citas.append(re.sub(r'^\s*> ?', '', lineas[j]))
                j += 1
            yield 'cita', '\n'.join(citas).strip()
            i = j - 1
        elif i + 1 < len(lineas) and '|' in linea and separador_tabla(lineas[i + 1]):
            filas = [celdas(linea)]
            j = i + 2
            while j < len(lineas) and lineas[j].strip() and '|' in lineas[j]:
                filas.append(celdas(lineas[j]))
                j += 1
            yield 'tabla', filas
            i = j - 1
        elif re.match(r'^\s*(?:[-+*]|\d+[.)])\s+', linea):
            marca = re.match(r'^(\s*)([-+*]|\d+[.)])\s+(.+)', linea)
            if marca:
                yield 'lista', (len(marca[1]), marca[2], marca[3])
        elif re.fullmatch(r'\s*!\[[^\]]*\]\([^)]+\)\s*', linea):
            alt, ruta = re.match(r'^\s*!\[([^\]]*)\]\(([^)]+)\)', linea).groups()
            yield 'imagen', (alt, ruta)
        elif re.fullmatch(r'\s*---+\s*', linea):
            yield 'filete', None
        else:
            j = i + 1
            while j < len(lineas) and lineas[j].strip() and not marcas.match(lineas[j]):
                if j + 1 < len(lineas) and '|' in lineas[j] and separador_tabla(lineas[j + 1]):
                    break
                j += 1
            yield 'parrafo', ' '.join(s.strip() for s in lineas[i:j])
            i = j - 1
        i += 1


def generar(entrada, salida, oposicion):
    try:
        from reportlab.lib import colors
        from reportlab.lib.enums import TA_CENTER
        from reportlab.lib.pagesizes import A4
        from reportlab.lib.styles import ParagraphStyle
        from reportlab.lib.units import mm
        from reportlab.pdfbase import pdfmetrics
        from reportlab.pdfbase.ttfonts import TTFont
        from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, Image, HRFlowable
    except ImportError as exc:
        raise RuntimeError('No está disponible reportlab. Entrega el Markdown o un HTML imprimible; no se ha creado un PDF.') from exc

    primaria, secundaria, filete, fondo, palido, tinta, gris, nombre_opo = map(str, PALETAS[oposicion])
    familia, nombre_fuente = fuentes(pdfmetrics, TTFont, oposicion)
    negrita = 'EconomIA-Bold' if familia == 'EconomIA' else 'Times-Bold'
    def estilo(nombre, **opciones):
        return ParagraphStyle(nombre, fontName=familia, fontSize=11, leading=15, textColor=colors.HexColor(tinta), spaceAfter=6, **opciones)
    cuerpo = estilo('Cuerpo')
    celda = ParagraphStyle('Celda', parent=cuerpo, fontSize=9.5, leading=12, spaceAfter=0, splitLongWords=True)
    cabecera_tabla = ParagraphStyle('CabeceraTabla', parent=celda, fontName=negrita, textColor=colors.HexColor(primaria))
    portada = ParagraphStyle('Titulo', parent=cuerpo, fontName=negrita, fontSize=20, leading=25, textColor=colors.HexColor(primaria), spaceAfter=10, keepWithNext=True)
    seccion = ParagraphStyle('Seccion', parent=cuerpo, fontName=negrita, fontSize=13.5, leading=18, textColor=colors.HexColor(primaria), backColor=colors.HexColor(palido), borderPadding=5, spaceBefore=9, spaceAfter=8, keepWithNext=True)
    subseccion = ParagraphStyle('Subseccion', parent=cuerpo, fontName=negrita, fontSize=12, leading=15, textColor=colors.HexColor(secundaria), spaceBefore=8, keepWithNext=True)
    cita = ParagraphStyle('Cita', parent=cuerpo, backColor=colors.HexColor(fondo), borderPadding=6, leftIndent=5, rightIndent=5, spaceBefore=5, spaceAfter=9)
    aviso = ParagraphStyle('Aviso', parent=cita, backColor=colors.HexColor(palido), fontSize=9, leading=12)
    nota = ParagraphStyle('Pie', parent=cuerpo, textColor=colors.HexColor(gris), fontSize=9, leading=12, alignment=TA_CENTER)
    codigo = ParagraphStyle('Codigo', parent=cita, fontName='Courier', fontSize=9, leading=12)
    doc = SimpleDocTemplate(str(salida), pagesize=A4, leftMargin=19*mm, rightMargin=19*mm, topMargin=23*mm, bottomMargin=20*mm)
    text = entrada.read_text(encoding='utf-8-sig')
    base = entrada.resolve().parent
    historia = []
    inicio_aviso = 'Este informe lo ha redactado una IA'
    aviso_presente = False
    titulo_inicial = None
    imagenes_omitidas = 0

    with tempfile.TemporaryDirectory(prefix='economia-pdf-') as temporal:
        formulas = Formulas(temporal)
        for clase, valor in bloques(text):
            if clase == 'titulo':
                nivel, texto = valor
                if titulo_inicial is None and not historia and nivel == 1:
                    titulo_inicial = texto
                    historia.append(Paragraph(inline(texto, formulas), portada))
                    historia.append(HRFlowable(width='100%', thickness=1, color=colors.HexColor(filete), spaceAfter=8))
                else:
                    historia.append(Paragraph(inline(texto, formulas), seccion if nivel <= 2 else subseccion))
            elif clase == 'parrafo' or clase == 'cita':
                es_aviso = inicio_aviso in valor
                aviso_presente |= es_aviso
                historia.append(Paragraph(inline(valor, formulas), aviso if es_aviso else (cita if clase == 'cita' else cuerpo)))
            elif clase == 'lista':
                nivel, marca, texto = valor
                sangria = min(36, nivel * 4)
                estilo_lista = ParagraphStyle('Lista', parent=cuerpo, leftIndent=12+sangria, bulletIndent=sangria, spaceAfter=3)
                historia.append(Paragraph(inline(texto, formulas), estilo_lista, bulletText='•' if marca in '-+*' else marca))
            elif clase == 'tabla':
                ancho = max(len(fila) for fila in valor)
                datos = [[Paragraph(inline(c, formulas), cabecera_tabla if i == 0 else celda) for c in (fila + [''] * (ancho - len(fila)))] for i, fila in enumerate(valor)]
                try:
                    tabla = Table(datos, colWidths=[doc.width / ancho] * ancho, repeatRows=1, splitByRow=1, splitInRow=1)
                except TypeError:
                    tabla = Table(datos, colWidths=[doc.width / ancho] * ancho, repeatRows=1)
                tabla.setStyle(TableStyle([
                    ('VALIGN', (0, 0), (-1, -1), 'TOP'), ('TOPPADDING', (0, 0), (-1, -1), 4), ('BOTTOMPADDING', (0, 0), (-1, -1), 4),
                    ('LINEABOVE', (0, 0), (-1, 0), 0.8, colors.HexColor(tinta)), ('LINEBELOW', (0, 0), (-1, 0), 0.5, colors.HexColor(tinta)),
                    ('LINEBELOW', (0, -1), (-1, -1), 0.8, colors.HexColor(tinta)),
                ]))
                historia.extend([tabla, Spacer(1, 8)])
            elif clase == 'formula':
                resultado = formulas.imagen(valor, doc.width)
                if resultado:
                    archivo, ancho, alto = resultado
                    figura = Image(str(archivo), width=ancho, height=alto)
                    figura.hAlign = 'CENTER'
                    historia.extend([figura, Spacer(1, 5)])
                else:
                    historia.append(Paragraph(html.escape(valor), codigo))
            elif clase == 'imagen':
                alt, ruta = valor
                archivo = (base / ruta.strip('<>')).resolve()
                if archivo.is_relative_to(base) and archivo.is_file() and archivo.suffix.lower() in ('.png', '.jpg', '.jpeg', '.gif', '.webp'):
                    try:
                        figura = Image(str(archivo))
                        # Deja espacio para el texto, las fuentes y el aviso final junto a los gráficos.
                        alto_maximo = doc.height * (0.42 if figura.imageWidth >= figura.imageHeight else 0.65)
                        escala = min(1, doc.width / figura.imageWidth, alto_maximo / figura.imageHeight)
                        figura.drawWidth = figura.imageWidth * escala
                        figura.drawHeight = figura.imageHeight * escala
                        figura.hAlign = 'CENTER'
                        historia.append(figura)
                    except Exception:
                        imagenes_omitidas += 1
                        historia.append(Paragraph('Imagen no disponible: ' + html.escape(alt or ruta), nota))
                else:
                    imagenes_omitidas += 1
                    historia.append(Paragraph('Imagen no disponible: ' + html.escape(alt or ruta), nota))
                if alt:
                    historia.append(Paragraph(inline(alt, formulas), nota))
            elif clase == 'codigo':
                historia.append(Paragraph(html.escape(valor).replace(' ', '&nbsp;').replace('\n', '<br/>'), codigo))
            elif clase == 'filete':
                historia.append(HRFlowable(width='100%', thickness=0.5, color=colors.HexColor(filete), spaceBefore=4, spaceAfter=6))
        if not historia:
            historia.append(Paragraph('Documento sin contenido.', cuerpo))
        if not aviso_presente:
            historia.append(Paragraph(html.escape(AVISO), aviso))

        def decorar(canvas, documento):
            canvas.saveState()
            ancho, alto = A4
            izquierda, derecha = documento.leftMargin, ancho - documento.rightMargin
            canvas.setFont(familia, 8)
            canvas.setFillColor(colors.HexColor(primaria))
            canvas.drawString(izquierda, alto - 13*mm, 'EconomIA · Oposición a ' + nombre_opo)
            canvas.setStrokeColor(colors.HexColor(filete))
            canvas.setLineWidth(0.6)
            canvas.line(izquierda, alto - 15*mm, derecha, alto - 15*mm)
            canvas.line(izquierda, 15*mm, derecha, 15*mm)
            canvas.setFillColor(colors.HexColor(gris))
            canvas.drawString(izquierda, 11*mm, 'manuelcabadogarcia.es' if oposicion == 'dce' else 'victorgutierrezmarcos.es')
            canvas.drawRightString(derecha, 11*mm, 'Página ' + str(documento.page))
            canvas.restoreState()

        doc.title = titulo_inicial or entrada.stem
        doc.author = 'EconomIA'
        doc.build(historia, onFirstPage=decorar, onLaterPages=decorar)
        print('PDF creado:', salida)
        print('Tipografía:', nombre_fuente)
        if formulas.fallos:
            print(f'Aviso: {formulas.fallos} fórmula(s) se han conservado como texto LaTeX.')
        if imagenes_omitidas:
            print(f'Aviso: {imagenes_omitidas} imagen(es) no se han podido incorporar.')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('entrada', type=Path)
    p.add_argument('--oposicion', choices=PALETAS, default='tcee')
    p.add_argument('-o', '--salida', type=Path)
    a = p.parse_args()
    salida = a.salida or a.entrada.with_suffix('.pdf')
    if a.entrada.resolve() == salida.resolve():
        p.error('La salida debe ser distinta del Markdown de entrada.')
    try:
        generar(a.entrada, salida, a.oposicion)
    except (OSError, RuntimeError) as exc:
        print(f'Error: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
