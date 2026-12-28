#!/bin/zsh
set -eu
cd "$(dirname "$0")"
exec xcrun python3 Tools/Simulator.py "$@"
