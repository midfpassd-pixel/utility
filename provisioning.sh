#!/bin/bash

# =============================================================================
# Z-IMAGE-TURBO  MAX REALISM WORKFLOW  (V1.6)  —  vast.ai provisioning script
# -----------------------------------------------------------------------------
# Format: AI-Dock / ComfyUI provisioning script.
# The official vast.ai "ComfyUI" template (ghcr.io/ai-dock/comfyui) sources this
# file on first boot and calls provisioning_start. Point the template's
# PROVISIONING_SCRIPT env var at the RAW URL of this file.
#
# It installs every custom node and downloads every model listed in
# Z-IMAGE-TURBO_Workflow_Guide_V1_6.md into the correct ComfyUI model folder.
#
# TOKENS (set as env vars in the vast.ai template, NOT hard-coded here):
#   CIVITAI_TOKEN  - required for the CivitAI downloads (checkpoint, VAE, LoRA,
#                    adult detailer models). Get one at civitai.com > Account >
#                    API Keys. Without it those files are SKIPPED.
#   HF_TOKEN       - optional; only needed if a HuggingFace file is gated.
#
# FLAGS (optional env vars, default shown):
#   INSTALL_ADULT_DETAILERS=false   set to "true" to also pull the Section 11
#                                   optional NSFW detector/checkpoint/LoRA files.
# =============================================================================

set -u

# --- Config --------------------------------------------------------------------
INSTALL_ADULT_DETAILERS="${INSTALL_ADULT_DETAILERS:-false}"

# Custom nodes (Section 4 of the guide)
NODES=(
    "https://github.com/MONKEYFOREVER2/HydroSharksampler"
    "https://github.com/MONKEYFOREVER2/comfyui-quantum-spectral-nodes"
    "https://github.com/MONKEYFOREVER2/comfyui-advanced-denoiser"
    "https://github.com/MONKEYFOREVER2/ComfyUI-CameraForensicRealism"
    "https://github.com/MONKEYFOREVER2/ComfyUI-ZenFaceDetailer"
    "https://github.com/ltdrdata/ComfyUI-Impact-Pack"
    "https://github.com/rgthree/rgthree-comfy"
    # Manager is usually preinstalled on the AI-Dock image; harmless if it is.
    "https://github.com/ltdrdata/ComfyUI-Manager"
)

# --- HuggingFace models (public, no CivitAI token needed) ----------------------
# Format: "URL|SUBFOLDER|FILENAME"
HF_MODELS=(
    # Text encoder (Qwen 3 4B)  -> models/text_encoders/
    "https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/text_encoders/qwen_3_4b.safetensors|text_encoders|qwen_3_4b.safetensors"
    # Diffusion model (Comfy-Org fp8 build). The workflow's UNETLoader default is
    # zImageTurboQuantized_fp8ScaledE4m3fnKJ.safetensors — if this filename
    # differs, just reselect it in the UNETLoader node once.
    "https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/diffusion_models/z_image_turbo_fp8_e4m3fn.safetensors|diffusion_models|z_image_turbo_fp8_e4m3fn.safetensors"
    # VAE
    "https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/vae/z_image_vae.safetensors|vae|z_image_vae.safetensors"
    # Upscale / restoration models
    "https://huggingface.co/f5aiteam/Upscaler_Models/resolve/main/1xDeNoise_realplksr_otf.pth|upscale_models|1xDeNoise_realplksr_otf.pth"
    "https://huggingface.co/uwg/upscaler/resolve/main/ESRGAN/1x-ITF-SkinDiffDetail-Lite-v1.pth|upscale_models|1x-ITF-SkinDiffDetail-Lite-v1.pth"
    "https://huggingface.co/Kim2091/UltraSharpV2/resolve/main/4x-UltraSharpV2.safetensors|upscale_models|4x-UltraSharpV2.safetensors"
)

# --- CivitAI models (need CIVITAI_TOKEN) ---------------------------------------
# Format: "MODEL_VERSION_ID|SUBFOLDER|FILENAME"
# The version id is the number after /api/download/models/. RealisticSnapshot's
# id is resolved at runtime from its model page if not pinned; here we pin the
# Z-Image checkpoint version from the guide (2445746).
CIVITAI_MODELS=(
    # Z-Image-Turbo checkpoint package (modelVersionId 2445746)
    "2445746|diffusion_models|zImageTurbo_civitai.safetensors"
    # RealisticSnapshot Z-Image-Turbo LoRA (model 2268008 -> resolved below)
    "MODEL:2268008|loras|RealisticSnapshot_ZImageTurbo.safetensors"
)

# --- Optional adult detailer models (Section 11) -------------------------------
CIVITAI_ADULT_MODELS=(
    "MODEL:573152|checkpoints|Lustify_SDXL_NSFW.safetensors"
    "MODEL:138918|ultralytics/bbox|adetailer_female_breast.pt"
    "MODEL:150872|ultralytics/bbox|adetailer_vagina_pussy.pt"
    "MODEL:86788|loras|Real_Pussy_Lily.safetensors"
)

# =============================================================================
# Implementation
# =============================================================================

function provisioning_start() {
    provisioning_find_comfy
    provisioning_print_header
    provisioning_get_nodes
    provisioning_make_dirs

    for entry in "${HF_MODELS[@]}"; do
        IFS='|' read -r url sub name <<< "$entry"
        provisioning_download "$url" "${COMFYUI_DIR}/models/${sub}" "$name" ""
    done

    if [[ -n "${CIVITAI_TOKEN:-}" ]]; then
        for entry in "${CIVITAI_MODELS[@]}"; do
            provisioning_civitai "$entry"
        done
        if [[ "$INSTALL_ADULT_DETAILERS" == "true" ]]; then
            for entry in "${CIVITAI_ADULT_MODELS[@]}"; do
                provisioning_civitai "$entry"
            done
        fi
    else
        printf "\n[WARN] CIVITAI_TOKEN not set — skipping CivitAI downloads\n"
        printf "       (Z-Image checkpoint, VAE package, RealisticSnapshot LoRA,\n"
        printf "        and optional adult detailers). Set CIVITAI_TOKEN to fetch them.\n\n"
    fi

    provisioning_print_end
}

# Locate the ComfyUI install regardless of image layout.
function provisioning_find_comfy() {
    if [[ -n "${COMFYUI_DIR:-}" && -d "$COMFYUI_DIR" ]]; then return; fi
    # Search order covers vastai/comfy, AI-Dock, and generic layouts.
    for d in \
        /opt/workspace-internal/ComfyUI \
        "${WORKSPACE:-/workspace}/ComfyUI" \
        /workspace/ComfyUI \
        /opt/ComfyUI \
        /ComfyUI; do
        if [[ -d "$d" ]]; then COMFYUI_DIR="$d"; return; fi
    done
    # Last resort: find it anywhere under common roots.
    local found
    found="$(find /opt /workspace /root -maxdepth 3 -type d -name ComfyUI 2>/dev/null | head -1)"
    if [[ -n "$found" ]]; then COMFYUI_DIR="$found"; return; fi
    COMFYUI_DIR="${WORKSPACE:-/workspace}/ComfyUI"
}

function provisioning_make_dirs() {
    mkdir -p \
        "${COMFYUI_DIR}/models/diffusion_models" \
        "${COMFYUI_DIR}/models/vae" \
        "${COMFYUI_DIR}/models/text_encoders" \
        "${COMFYUI_DIR}/models/loras" \
        "${COMFYUI_DIR}/models/upscale_models" \
        "${COMFYUI_DIR}/models/checkpoints" \
        "${COMFYUI_DIR}/models/ultralytics/bbox"
}

function provisioning_get_nodes() {
    for repo in "${NODES[@]}"; do
        dir="${repo##*/}"; dir="${dir%%\?*}"
        path="${COMFYUI_DIR}/custom_nodes/${dir}"
        if [[ -d "$path" ]]; then
            printf "Updating node: %s\n" "$dir"
            ( cd "$path" && git pull --ff-only 2>/dev/null || true )
        else
            printf "Cloning node: %s\n" "$dir"
            git clone --recursive "${repo%%\?*}" "$path" || continue
        fi
        if [[ -f "${path}/requirements.txt" ]]; then
            printf "  installing requirements for %s\n" "$dir"
            pip install --no-cache-dir -r "${path}/requirements.txt" || true
        fi
    done
}

# provisioning_download URL DEST_DIR FILENAME EXTRA_AUTH_HEADER
function provisioning_download() {
    local url="$1" dest="$2" name="$3" auth="$4"
    mkdir -p "$dest"
    if [[ -s "${dest}/${name}" ]]; then
        printf "  exists, skip: %s\n" "$name"
        return
    fi
    printf "  downloading: %s\n" "$name"
    local hdr=()
    [[ -n "$auth" ]] && hdr=(--header="$auth")
    wget "${hdr[@]}" -q --show-progress -O "${dest}/${name}.part" "$url" \
        && mv "${dest}/${name}.part" "${dest}/${name}" \
        || { printf "  [FAIL] %s\n" "$name"; rm -f "${dest}/${name}.part"; }
}

# CivitAI entry: "VERSIONID|sub|name"  or  "MODEL:MODELID|sub|name"
function provisioning_civitai() {
    IFS='|' read -r id sub name <<< "$1"
    local version="$id"
    if [[ "$id" == MODEL:* ]]; then
        local mid="${id#MODEL:}"
        version="$(curl -s "https://civitai.com/api/v1/models/${mid}" \
            | grep -o '"id":[0-9]*' | head -1 | grep -o '[0-9]*')"
        if [[ -z "$version" ]]; then
            printf "  [FAIL] could not resolve CivitAI model %s\n" "$mid"; return
        fi
    fi
    local url="https://civitai.com/api/download/models/${version}?token=${CIVITAI_TOKEN}"
    provisioning_download "$url" "${COMFYUI_DIR}/models/${sub}" "$name" ""
}

function provisioning_print_header() {
    printf "\n##############################################\n"
    printf "#  Z-IMAGE-TURBO V1.6  —  vast.ai provisioning\n"
    printf "#  ComfyUI dir: %s\n" "$COMFYUI_DIR"
    printf "#  Adult detailers: %s\n" "$INSTALL_ADULT_DETAILERS"
    printf "##############################################\n\n"
}

function provisioning_print_end() {
    printf "\n##############################################\n"
    printf "#  Provisioning complete.\n"
    printf "#  1. Copy your workflow .json into %s/user/default/workflows/\n" "$COMFYUI_DIR"
    printf "#     (or drag it onto the canvas in the browser).\n"
    printf "#  2. Confirm UNETLoader / CLIPLoader / VAELoader filenames.\n"
    printf "##############################################\n\n"
}

provisioning_start
