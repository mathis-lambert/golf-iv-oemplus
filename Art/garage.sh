#!/bin/bash
# The whole workshop, from the drawings to the resources of the app. About thirty minutes on an M1 Pro.
# Usage, from the root of the project: Art/garage.sh [prints] [model] [tiles] [bake [samples]] [compose] [panorama]. Everything without argument.
set -euo pipefail
cd "$(dirname "$0")/.."
blender=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
# Blender sometimes falls while it opens the graphics chip: one more try
run() { try "$@" || { echo "again: $*"; try "$@"; }; }
try() { "$blender" --background --factory-startup --python-exit-code 1 -t 4 -P "$@" 2>&1 | grep -E "Error|Traceback|line [0-9]+|ATLAS|SIZE all|LIGHT|RADIANCE|WROTE" || test "${PIPESTATUS[0]}" = 0; }
wanted() { [ -z "$steps" ] || [[ " $steps " == *" $1 "* ]]; }
samples=96
steps=""
for word in "$@"; do if [[ $word =~ ^[0-9]+$ ]]; then samples=$word; else steps+="$word "; fi; done
if wanted prints; then run Art/garage_lines.py; swift Art/garage_prints.swift; fi
if wanted model; then run Art/garage.py -- model; swift Art/garage_scene.swift; fi
if wanted tiles; then run Art/garage.py -- tiles; fi
if wanted bake; then
    for mode in day night; do for part in Walls Ceiling Floor Props; do run Art/garage.py -- bake $mode $part "$samples"; done; done
fi
if wanted compose; then run Art/garage.py -- compose; swiftc -O Art/garage_textures.swift -o .build/garage/textures; .build/garage/textures; fi
# mean radiance of the two reflections: the exposure of the paint depends on it
if wanted panorama; then for mode in day night; do run Art/garage.py -- panorama $mode; done; run Art/garage.py -- reflections 0.827 0.119; fi
