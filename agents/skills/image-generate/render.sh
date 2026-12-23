#!/usr/bin/env bash
# Usage: render.sh <output.png> <width> <height> <seed> < prompt.txt
set -euo pipefail

output=$1 width=$2 height=$3 seed=$4
models=$HOME/models/krea2
prompt=$(cat)

if [[ -e $output ]]; then
    echo "$output already exists" >&2
    exit 1
fi

nice -n 15 sd-cli \
    --diffusion-model "$models/Krea-2-Turbo-Q8_0.gguf" \
    --llm "$models/Qwen3VL-4B-Instruct-Q8_0.gguf" \
    --vae "$models/wan_2.1_vae.safetensors" \
    --lora-model-dir "$models" \
    --params-backend disk --vae-tiling --threads 4 \
    --steps 8 --cfg-scale 1.0 --sampling-method euler \
    -W "$width" -H "$height" -s "$seed" -p "$prompt" -o "$output" &
renderer=$!

# The GPU shares system memory, so stop before the desktop runs out. MemAvailable leaves out the freed GPU
# memory that the kernel holds in GPUReclaim until something needs it
while kill -0 "$renderer" 2>/dev/null; do
    available=$(awk '/^(MemAvailable|GPUReclaim):/ {total += $2} END {print int(total / 1024)}' /proc/meminfo)

    if ((available < 1500)); then
        echo "Stopped: only $available MiB of memory left" >&2
        kill "$renderer"
        break
    fi

    sleep 1
done

wait "$renderer"
