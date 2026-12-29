#!/usr/bin/env bash
# Lanza Obscura (navegador sin interfaz para IA, https://github.com/h4ckf0r0day/obscura).
# La primera vez descarga la versión fijada, comprueba su SHA-256 y la guarda en ~/.cache/obscura.
#   scripts/obscura.sh mcp --slim                                  servidor MCP (lo usa .mcp.json)
#   scripts/obscura.sh fetch URL --quiet --dump markdown           leer una página
# Todos los mensajes van a stderr: stdout es el canal del protocolo MCP.
# Para subir de versión: cambiar VERSION y las sumas (fichero SHA256SUMS de la release).
set -euo pipefail

VERSION=0.3.0
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)  PLAT=x86_64-linux;  SUMA=ec768f4ebe0148c32985e62114397a86974691e9f0364d14b24057aab4df1bdd ;;
    Linux-aarch64) PLAT=aarch64-linux; SUMA=36175040350220dcb4b73624b5b056aa975b6fcb4a455f1e58ace0bcf7366082 ;;
    Darwin-arm64)  PLAT=aarch64-macos; SUMA=74a613f48712f0d2668599d71819db5087e86e23617b4f4c4fbb498d71d606c8 ;;
    Darwin-x86_64) PLAT=x86_64-macos;  SUMA=5f3f756a7c8f576179527db4f748bc995a9e1239851e52d192dde985e17b35ec ;;
    *) echo "obscura.sh: sistema no contemplado ($(uname -sm)); en Windows, usar WSL" >&2; exit 1 ;;
esac

BASE="${XDG_CACHE_HOME:-$HOME/.cache}/obscura"
DESTINO="$BASE/$VERSION"
if [ ! -x "$DESTINO/obscura" ]; then
    mkdir -p "$BASE"
    TMP="$(mktemp -d "$BASE/descarga.XXXXXX")"
    trap 'rm -rf "$TMP"' EXIT
    echo "obscura.sh: descargando Obscura $VERSION ($PLAT)…" >&2
    curl -fsSL -o "$TMP/o.tar.gz" \
        "https://github.com/h4ckf0r0day/obscura/releases/download/v$VERSION/obscura-$PLAT.tar.gz"
    if command -v sha256sum >/dev/null; then REAL="$(sha256sum "$TMP/o.tar.gz")"; else REAL="$(shasum -a 256 "$TMP/o.tar.gz")"; fi
    if [ "${REAL%% *}" != "$SUMA" ]; then
        echo "obscura.sh: la suma SHA-256 no coincide; no se instala" >&2
        exit 1
    fi
    mkdir "$TMP/bin"
    tar xzf "$TMP/o.tar.gz" -C "$TMP/bin"
    # Si otra sesión lo ha instalado entretanto, vale la suya
    [ -x "$DESTINO/obscura" ] || mv "$TMP/bin" "$DESTINO"
    rm -rf "$TMP"
    trap - EXIT
fi
exec "$DESTINO/obscura" "$@"
