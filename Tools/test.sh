#!/bin/bash
source "$(dirname "$0")/swift-env.sh"
swiftc "${flags[@]}" "${core[@]}" Tests/Checks.swift -o "$scratch/Checks"
"$scratch/Checks" "$scratch/fixtures"
swiftc "${flags[@]}" Sources/{Status,IslandModel,Placement,LuluMotion}.swift Tests/Interaction.swift -o "$scratch/Interaction"
"$scratch/Interaction"
