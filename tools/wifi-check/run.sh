#!/bin/zsh
# Compila la logica del Wi-Fi con le sue prove e le esegue.
set -euo pipefail
cd "${0:A:h}/../.."
mkdir -p build
swiftc -swift-version 5 tools/wifi-check/main.swift Sources/Core/*.swift -o build/wifi-check
build/wifi-check
