#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
python3 -B -m unittest discover -s Tests -p test_cast.py
swiftc -swift-version 5 Sources/{Actions,CastRemote,Frames,Gestures,Media,AppOptions,Radio}.swift Tests/Checks.swift -o .build/checks
.build/checks
