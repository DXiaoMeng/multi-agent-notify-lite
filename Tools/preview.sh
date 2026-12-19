#!/bin/bash
source "$(dirname "$0")/swift-env.sh"
swiftc "${flags[@]}" "${core[@]}" "${views[@]}" Tests/Render.swift -o "$scratch/Render"
cp Resources/{lulu,agy,claude,codex}.png "$scratch/"
if [[ "${1:-}" == --positions ]]; then
    echo "$scratch"
    "$scratch/Render" "$scratch" --positions
else
    mkdir -p Previews
    "$scratch/Render" "$PWD/Previews" "$@"
fi
