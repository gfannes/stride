#!/bin/sh
set -eu
mkdir -p zig-out/bin
build_dir=$(mktemp -d zig-out/bin/stride.XXXXXX)
trap 'rm -f "$build_dir/stride"; rmdir "$build_dir"' EXIT
zig build-exe main.zig -lc /lib64/libncursesw.so.6 /lib64/libtinfo.so.6 -femit-bin="$build_dir/stride"
mv "$build_dir/stride" zig-out/bin/stride
rmdir "$build_dir"
trap - EXIT
exec zig-out/bin/stride
