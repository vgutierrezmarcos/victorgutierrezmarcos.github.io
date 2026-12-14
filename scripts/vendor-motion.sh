#!/bin/bash
# Rehace vendor/motion.min.js: solo lo que usa animaciones.js de Motion (MIT), como global window.Motion.
# Uso: bash scripts/vendor-motion.sh [versión]   (por defecto, la fijada abajo)
set -e
V=${1:-15.0.2}
RAIZ=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cd "$T"
npm init -y >/dev/null
npm i --silent motion@$V esbuild >/dev/null
cat > entrada.js <<'JS'
export { animate } from 'motion/mini';
export { inView, stagger, spring } from 'motion';
JS
npx esbuild entrada.js --bundle --minify --format=iife --global-name=Motion --legal-comments=none --define:process.env.NODE_ENV='"production"' \
  --banner:js="/*! Motion $V (motion.dev) | MIT License | Copyright (c) Motion Division */" \
  --outfile="$RAIZ/vendor/motion.min.js"
echo "vendor/motion.min.js: $(wc -c < "$RAIZ/vendor/motion.min.js") bytes (Motion $V)"
