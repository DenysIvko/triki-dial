#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 Sources/{Actions,Frames,Gestures,Media,AppOptions,Radio,ProductAnalytics}.swift Tests/Checks.swift -o .build/checks
.build/checks
