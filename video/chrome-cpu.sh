#!/bin/sh
# Avoid tiled GPU raster corruption in headless Chrome on macOS.
exec "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --run-all-compositor-stages-before-draw --disable-partial-raster --disable-gpu --disable-gpu-rasterization "$@"
