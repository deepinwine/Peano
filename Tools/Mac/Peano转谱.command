#!/bin/zsh
set -eu
cd "$(dirname "$0")"
exec xcrun swift Convert.swift "$@"
