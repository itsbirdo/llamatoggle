#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

mkdir -p AppIcon.iconset
swift render-icons.swift
iconutil -c icns AppIcon.iconset -o AppIcon.icns
