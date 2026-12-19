#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 $(find Sources -name '*.swift' ! -name main.swift) Tests/Launch.swift -o .build/launch
.build/launch "$@"
