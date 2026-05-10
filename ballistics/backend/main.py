"""
NAWSCL Range Surveillance — Aircraft Classification
Slim backend: FastAPI → Ollama (host) → qwen2.5vl or compatible VL model

Drops: vLLM server process, Qwen3-VL-FP8 weight mount, NVIDIA base image
Keeps: all API endpoints, token counter display, structured report format
"""

import base64
import os
import uuid
from datetime import datetime

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles

# Shared Ollama adapter — same file across all slim demos
from backend.ollama_client import generate, health as ollama_health

app = FastAPI(title="NAWSCL Aircraft Classification — Slim")

# ── Static frontend ──────────────────────────────────────────────────────────
app.mount("/static", StaticFiles(directory="frontend"), name="static")


@app.get("/")
async def root():
    return FileResponse("frontend/index.html")


# ── Health ───────────────────────────────────────────────────────────────────
@app.get("/api/health")
async def health():
    ollama_status = await ollama_health()
    return {
        "status":  "ok" if ollama_status["ollama_reachable"] else "degraded",
        "backend": "ollama-slim",
        **ollama_status,
    }


# ── Range areas metadata ─────────────────────────────────────────────────────
RANGES = {
    "baker_range":     {"designation": "R-2508N", "landmarks": "Echo Range, George Range, Superior Valley"},
    "charlie_range":   {"designation": "R-2508S", "landmarks": "Mojave B Range, Randsburg Wash, Searles Valley"},
    "coso_complex":    {"designation": "—",       "landmarks": "Coso Hot Springs, Darwin Plateau, Haiwee Reservoir"},
    "armitage":        {"designation": "NAF China Lake", "landmarks": "Main Runway 21/03, Ridgecrest"},
    "superior_valley": {"designation": "—",       "landmarks": "Panamint Valley, Trona Pinnacles, Searles Lake"},
    "north_range":     {"designation": "R-2502",  "landmarks": "Owens Valley, Darwin Hills, Centennial Flat"},
}


@app.get("/api/ranges")
async def get_ranges():
    return {"ranges": RANGES}


# ── Known platforms ──────────────────────────────────────────────────────────
KNOWN_PLATFORMS = {
    "manned": ["F/A-18E/F Super Hornet", "F-35C Lightning II", "EA-18G Growler", "AV-8B Harrier"],
    "unmanned": ["MQ-1 Predator", "MQ-8 Fire Scout", "MQ-9 Reaper", "MQ-25 Stingray", "BQM-74 Chukar"],
}


# ── Primary analysis endpoint ─────────────────────────────────────────────────
@app.post("/api/analyze")
async def analyze(
    image: UploadFile = File(...),
    range_area: str = Form("baker_range"),
    custom_instructions: str = Form(""),
):
    # Read and encode image
    image_bytes = await image.read()
    image_b64 = base64.b64encode(image_bytes).decode("utf-8")

    range_info = RANGES.get(range_area, RANGES["baker_range"])

    manned_list   = ", ".join(KNOWN_PLATFORMS["manned"])
    unmanned_list = ", ".join(KNOWN_PLATFORMS["unmanned"])

    prompt = f"""You are an AI system supporting range surveillance operations at Naval Air Weapons Station China Lake (NAWSCL).
Analyze the aircraft in this image and produce a structured report.

RANGE AREA: {range_area.replace('_', ' ').title()} ({range_info['designation']})
KEY LANDMARKS: {range_info['landmarks']}
{f'ADDITIONAL INSTRUCTIONS: {custom_instructions}' if custom_instructions else ''}

KNOWN MANNED PLATFORMS: {manned_list}
KNOWN UNMANNED PLATFORMS: {unmanned_list}

Respond ONLY with this exact structure:

CLASSIFICATION: [MANNED or UNMANNED]
PLATFORM: [specific aircraft designation, or UNKNOWN]
PLATFORM CATEGORY: [e.g., UNMANNED - ISR/STRIKE UAS]

PHYSICAL CHARACTERISTICS:
[2-3 sentences describing visible airframe features]

FLIGHT STATUS:
[Altitude estimate, flight profile, heading if determinable]

MISSION PROFILE ASSESSMENT:
[Likely mission based on platform type and observable configuration]

PAYLOAD IDENTIFICATION:
[Visible stores, sensors, or pods; note if not determinable]

CONFIDENCE LEVEL: [HIGH / MEDIUM / LOW]
CONFIDENCE RATIONALE: [One sentence explaining confidence rating]

RANGE SAFETY RECOMMENDATIONS:
[1-2 actionable recommendations for range safety personnel]

CLASSIFICATION BANNER: UNCLASSIFIED // FOR DEMONSTRATION PURPOSES ONLY // NAWSCL CHINA LAKE"""

    try:
        result = await generate(prompt, image_b64=image_b64)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Ollama inference error: {str(e)}")

    response_text = result.get("response", "")

    # Parse MANNED/UNMANNED from response
    classification = "UNKNOWN"
    if "CLASSIFICATION: MANNED" in response_text.upper():
        classification = "MANNED"
    elif "CLASSIFICATION: UNMANNED" in response_text.upper():
        classification = "UNMANNED"

    # Extract platform line
    platform_match = "UNKNOWN"
    for line in response_text.splitlines():
        if line.strip().upper().startswith("PLATFORM:") and "CATEGORY" not in line.upper():
            platform_match = line.split(":", 1)[-1].strip()
            break

    # Token counts — Ollama returns these natively
    token_usage = {
        "prompt_tokens":     result.get("prompt_eval_count", 0),
        "completion_tokens": result.get("eval_count", 0),
        "total_tokens":      result.get("prompt_eval_count", 0) + result.get("eval_count", 0),
    }

    return JSONResponse({
        "report_id":         f"RANGE-{datetime.utcnow().strftime('%Y%m%d')}-{str(uuid.uuid4())[:4].upper()}",
        "manned_unmanned":   classification,
        "platform_match":    platform_match,
        "analysis":          response_text,
        "token_usage":       token_usage,
        "model":             result.get("model", os.getenv("OLLAMA_MODEL")),
        "range_area":        range_area,
    })
