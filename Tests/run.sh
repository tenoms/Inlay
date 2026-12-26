#!/bin/zsh
# Checks everything that does not need a phone.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
Tests/keeper.sh & keeper=$!
clang -fobjc-arc -c Tests/Driver.m -o .build/Driver.o
swiftc -swift-version 5 -sanitize=address -import-objc-header Tests/Driver.h Sources/{Core,Radio}/*.swift Sources/App/System.swift Tests/main.swift .build/Driver.o -o .build/tests
ln -sf /usr/bin/true .build/keeper  # what a tap starts. The worker is in the tests already
.build/tests
wait $keeper
