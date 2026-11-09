#!/bin/zsh
cd "$(dirname "$0")"
if [[ -x "./Acornsoft AVIATOR.app/Contents/MacOS/acornsoft_aviator" ]]; then
    exec "./Acornsoft AVIATOR.app/Contents/MacOS/acornsoft_aviator"
elif [[ -x "./target/release/acornsoft_aviator" ]]; then
    exec "./target/release/acornsoft_aviator"
else
    cargo run --release --offline
fi
