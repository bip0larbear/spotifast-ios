#!/bin/bash
# Karaoke's song remover (Sources/SongCut.swift), compiled into Models/ for the app.
# UVR-MDX-NET Voc FT by Kimberley Jensen for Ultimate Vocal Remover, made ready
# for iPhones by gyoom, MIT. Not kept in the repo: 32 MB, and not ours. A fixed
# version, checked, so a build never takes in anything else.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d Models/VoiceRemover.mlmodelc ] && exit 0
at=https://huggingface.co/gyoom/UVR-MDX-CoreML/resolve/aa27ab16896fdb298cdb73cceb76c950e7580c00/UVR-MDX-NET-Voc_FT.mlpackage
to=build/model/VoiceRemover.mlpackage
mkdir -p "$to/Data/com.apple.CoreML/weights" Models
while read -r sum name; do
  curl -sfL --retry 5 --retry-all-errors --max-time 120 "$at/$name" -o "$to/$name"
  echo "$sum  $to/$name" | shasum -a 256 -c
done <<'FILES'
966971d49a91cbd9d43d15e40ca61e95aac72fcfe0e0acd3ece5df9818680b34 Manifest.json
bdd6a5c0b2d3d9eae431f82a58e194c43f08cc3f9da664fdb4daa9d7c4b9bc43 Data/com.apple.CoreML/model.mlmodel
ee8aeba2251618d8248bfc3bbad49bb5d3b3ee0b6caa47182e08f2e5e3131c22 Data/com.apple.CoreML/weights/weight.bin
FILES
xcrun coremlc compile "$to" Models
ls -la Models/VoiceRemover.mlmodelc
