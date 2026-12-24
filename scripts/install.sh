#!/bin/zsh
# Development: rebuild and reinstall with your current widgets and language (no questions).
cd "$(dirname "$0")/.." && exec ./install.sh --reinstall --yes "$@"
