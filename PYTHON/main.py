#!/usr/bin/env python3
"""
Acornsoft AVIATOR (1983 BBC Model B) - Modern Python Port.
Written by Mark Moxon / Geoff Crammond 6502 Disassembly Reconstruction.
"""

from __future__ import annotations
import argparse
import os
import sys

# Ensure current directory is on PYTHONPATH
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from aviator.game import AviatorGame


def main() -> None:
    parser = argparse.ArgumentParser(description="Acornsoft AVIATOR (BBC Model B Edition)")
    parser.add_argument("--fps", type=float, help="Force frame rate (e.g. 12.5 for authentic BBC, 60 for smooth)")
    parser.add_argument("--hires", action="store_true", help="Launch in High-Resolution vector mode")
    parser.add_argument("--no-scanlines", action="store_true", help="Disable CRT scanline simulation")
    parser.add_argument("--no-sound", action="store_true", help="Mute all audio output")
    args = parser.parse_args()

    base_dir = os.path.dirname(os.path.abspath(__file__))
    game = AviatorGame(base_dir=base_dir)

    if args.hires:
        game.renderer.hires_mode = True
    if args.no_scanlines:
        game.renderer.scanlines = False
    if args.no_sound:
        game.sound.enabled = False
    if args.fps is not None and args.fps < 30:
        game.authentic_fps = True

    try:
        game.run()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
