#!/usr/bin/env bash
# Build web-friendly tutor avatars from the iOS Ready Player Me exports.
#
#   ../LayRuna/Avatars/Personalities/{id}_tutor.glb  ->  public/avatars/{id}.glb
#
# Pipeline (glTF Transform CLI, one step at a time so nothing joins/flattens the
# skinned mesh or touches its morph targets):
#   dedup -> prune -> resize textures (max 1024) -> WebP textures -> meshopt
# Meshopt keeps morph targets (they are quantized, not dropped); the loader must
# register three's MeshoptDecoder (see src/components/TutorAvatar.tsx).
# After compressing, each file is checked for viseme_aa / jawOpen / eyeBlinkLeft.
# If meshopt ever loses them, the script retries with no geometry compression.
#
# Usage: bash scripts/compress_avatars.sh   (from web/)
set -euo pipefail

cd "$(dirname "$0")/.."
SRC="../LayRuna/Avatars/Personalities"
OUT="public/avatars"
GT="npx --yes @gltf-transform/cli@4"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

has_morphs() {
  # Morph target names live in mesh.extras.targetNames of the GLB JSON chunk.
  node -e '
    const fs = require("fs");
    const b = fs.readFileSync(process.argv[1]);
    const len = b.readUInt32LE(12);
    const j = JSON.parse(b.subarray(20, 20 + len).toString("utf8"));
    const names = new Set();
    for (const m of j.meshes || []) for (const n of (m.extras && m.extras.targetNames) || []) names.add(n);
    const need = ["viseme_aa", "jawOpen", "eyeBlinkLeft"];
    const missing = need.filter((n) => !names.has(n));
    const targets = (j.meshes || []).reduce((s, m) => s + m.primitives.reduce((t, p) => t + ((p.targets || []).length), 0), 0);
    if (missing.length || targets === 0) { console.error("missing morphs:", missing.join(","), "targets:", targets); process.exit(1); }
    console.log("  morphs ok (" + names.size + " names, " + targets + " primitive targets)");
  ' "$1"
}

for id in sofia george kayla claudia fred; do
  in="$SRC/${id}_tutor.glb"
  out="$OUT/$id.glb"
  echo "== $id"
  $GT dedup "$in" "$TMP/a.glb" >/dev/null
  $GT prune "$TMP/a.glb" "$TMP/b.glb" >/dev/null
  $GT resize "$TMP/b.glb" "$TMP/c.glb" --width 1024 --height 1024 >/dev/null
  $GT webp "$TMP/c.glb" "$TMP/d.glb" --quality 90 >/dev/null
  $GT meshopt "$TMP/d.glb" "$TMP/e.glb" --level medium >/dev/null
  if has_morphs "$TMP/e.glb"; then
    cp "$TMP/e.glb" "$out"
  else
    echo "  meshopt dropped morph targets; falling back to uncompressed geometry"
    has_morphs "$TMP/d.glb"
    cp "$TMP/d.glb" "$out"
  fi
  printf "  %s  %s\n" "$(du -h "$out" | cut -f1)" "$out"
done
