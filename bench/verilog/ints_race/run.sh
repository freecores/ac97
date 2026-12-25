#!/bin/sh
# Runs tb.v with Icarus Verilog on rtl/verilog.
set -e
here=$(cd "$(dirname "$0")" && pwd)
rtl=$here/../../../rtl/verilog
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
iverilog -g2005 -I"$rtl" -y"$rtl" -Y.v -o "$work/tb.vvp" -s tb "$here/tb.v"
vvp -n "$work/tb.vvp" | grep -v finish
