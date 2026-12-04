#!/bin/sh
# Double-click to play Aviator (Python version).
# The first time, it sets up a private .venv folder here with pygame-ce.
cd "$(dirname "$0")" || exit 1
VENV_PY="./.venv/bin/python"

if ! "$VENV_PY" -c "import pygame" >/dev/null 2>&1; then
    echo "Aviator needs Python 3 and the pygame-ce package (about 10 MB, from PyPI),"
    echo "installed into a private .venv folder next to this file."
    printf "Set it up now? [Y/n] "
    read answer
    case "$answer" in
        ""|y|Y|yes|YES) ;;
        *) echo "Not set up."; exit 1 ;;
    esac
    if ! command -v python3 >/dev/null 2>&1; then
        echo "Python 3 is not installed: get it from https://www.python.org/downloads/"
        exit 1
    fi
    python3 -m venv ./.venv && "$VENV_PY" -m pip install --quiet -r PYTHON/requirements.txt || {
        echo "Setup failed."; exit 1; }
fi

exec "$VENV_PY" PYTHON/main.py "$@"
