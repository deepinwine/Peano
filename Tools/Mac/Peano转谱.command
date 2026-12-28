#!/bin/zsh
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
exec xcrun swift "$here/Convert.swift" "$@"
