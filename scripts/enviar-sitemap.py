#!/usr/bin/env python3
"""Vuelve a enviar sitemap.xml a Search Console para que Google lo baje ya.

Google baja el sitemap cuando quiere (el 30/11/2026 llevaba diez días sin hacerlo
y no conocía los 91 temas nuevos). Reenviarlo con la API de Search Console hace que
lo baje en el momento. Lo llama update-sitemap.yml cada vez que el sitemap cambia.

Sustituye a la tanda diaria de la Indexing API (indexar-google.yml, quitada el
30/11/2026): en un mes, de 285 avisos Google solo rastreó 4 páginas, porque esa API
es para ofertas de empleo y emisiones en directo. indexar-google.py sigue sirviendo
para ver el estado de indexación: python3 scripts/indexar-google.py --simular

    python3 scripts/enviar-sitemap.py

Clave: la misma de indexar-google.py ($GOOGLE_INDEXACION_CLAVE o
~/.config/oposicion-red/indexacion.json), «Propietario» en Search Console.
"""
import importlib.util
import json
import os
import time
import urllib.parse
import urllib.request

SITEMAP = 'https://www.victorgutierrezmarcos.es/sitemap.xml'

_spec = importlib.util.spec_from_file_location('indexar_google', os.path.join(os.path.dirname(__file__), 'indexar-google.py'))
ig = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ig)


def main():
    t = ig.token(ig.clave(False), 'https://www.googleapis.com/auth/webmasters')
    url = ('https://www.googleapis.com/webmasters/v3/sites/' + urllib.parse.quote(ig.SITIO, safe='')
           + '/sitemaps/' + urllib.parse.quote(SITEMAP, safe=''))
    cabecera = {'Authorization': f'Bearer {t}'}
    urllib.request.urlopen(urllib.request.Request(url, method='PUT', headers=cabecera), timeout=60)
    time.sleep(15)
    d = json.load(urllib.request.urlopen(urllib.request.Request(url, headers=cabecera), timeout=60))
    enviadas = sum(int(c.get('submitted', 0)) for c in d.get('contents', []))
    print(f'Sitemap enviado: Google lo bajó el {d.get("lastDownloaded")} con {enviadas} URL '
          f'({d.get("errors")} errores, {d.get("warnings")} avisos)')


if __name__ == '__main__':
    main()
