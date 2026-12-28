#!/bin/sh
# Avoid tiled GPU raster corruption in headless Chrome on macOS.
exec "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --disable-gpu --disable-gpu-rasterization "$@"
