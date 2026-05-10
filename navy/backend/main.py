"""
Maritime Surveillance Intelligence Generator
Slim backend: FastAPI → Ollama (host) → VL model

Drops: vLLM, Qwen3-VL-FP8 weight mount, NVIDIA base image
Keeps: full 6-section intel report, threat classification, token counter,
       region selection, synthetic geolocation narrative
"""

import base64
import os
import uuid
from datetime import datetime

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles

from backend.ollama_client import generate, health as ollama_health

app = FastAPI(title="Maritime Surveillance Intel — Slim")

app.mount("/static", StaticFiles(directory="frontend"), name="static")


@app.get("/")
async def root():
    return FileResponse("frontend/index.html")


@app.get("/api/health")
async def health():
    ollama_status = await ollama_health()
    return {
        "status":  "ok" if ollama_status["ollama_reachable"] else "degraded",
        "backend": "ollama-slim",
        **ollama_status,
    }


REGIONS = {
    "western_pacific":      {"coverage": "Philippine Sea, Taiwan Strait", "landmarks": "East China Sea, Taiwan Strait"},
    "south_china_sea":      {"coverage": "Spratly/Paracel Islands",        "landmarks": "Gulf of Tonkin"},
    "arabian_gulf":         {"coverage": "Persian Gulf region",             "landmarks": "Strait of Hormuz, Gulf of Oman"},
    "gulf_of_aden":         {"coverage": "Horn of Africa",                  "landmarks": "Bab el-Mandeb Strait, Djibouti"},
    "eastern_mediterranean":{"coverage": "Cyprus, Crete",                   "landmarks": "Suez Canal approaches"},
    "north_atlantic":       {"coverage": "Trans-Atlantic routes",           "landmarks": "GIUK Gap, Azores"},
    "indo_pacific":         {"coverage": "Southeast Asia straits",          "landmarks": "Malacca Strait, Singapore Strait"},
    "california_coast":     {"coverage": "Training region",                 "landmarks": "San Diego, Monterey Bay"},
}


@app.get("/api/regions")
async def get_regions():
    return {"regions": REGIONS}


@app.post("/api/analyze")
async def analyze(
    image: UploadFile = File(...),
    region: str = Form("western_pacific"),
    custom_instructions: str = Form(""),
):
    image_bytes = await image.read()
    image_b64   = base64.b64encode(image_bytes).decode("utf-8")

    region_info = REGIONS.get(region, REGIONS["western_pacific"])

    prompt = f"""You are a US Navy maritime surveillance AI system analyzing reconnaissance imagery.

OPERATING REGION: {region.replace('_', ' ').title()}
COVERAGE AREA: {region_info['coverage']}
KEY LANDMARKS: {region_info['landmarks']}
{f'SPECIAL INSTRUCTIONS: {custom_instructions}' if custom_instructions else ''}

Analyze the vessel or maritime activity in this image and generate a structured intelligence report.

Respond ONLY with this exact format:

VESSEL CLASSIFICATION: [MILITARY / COMMERCIAL / UNKNOWN]
VESSEL TYPE: [specific ship class or type]
ESTIMATED FLAG STATE: [country or UNKNOWN]
THREAT LEVEL: [NONE / LOW / MODERATE / HIGH / CRITICAL]

PHYSICAL CHARACTERISTICS:
[2-3 sentences: hull dimensions, superstructure, visible identifying features]

ACTIVITY ASSESSMENT:
[Current heading, speed estimate, formation if applicable, anchorage vs underway]

WEAPONS/SENSOR SYSTEMS:
[Visible weapons mounts, radar arrays, or electronic systems; NONE OBSERVED if clean]

CONFIDENCE LEVEL: [HIGH / MEDIUM / LOW]
CONFIDENCE RATIONALE: [One sentence]

RECOMMENDATIONS:
1. [Immediate action recommendation]
2. [Follow-up recommendation]

SYNTHETIC GEOLOCATION (DEMONSTRATION ONLY):
[Generate a plausible lat/long within the {region_info['coverage']} area — clearly labeled as synthetic]

CLASSIFICATION BANNER: UNCLASSIFIED // FOR DEMONSTRATION PURPOSES ONLY"""

    try:
        result = await generate(prompt, image_b64=image_b64)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Ollama inference error: {str(e)}")

    response_text = result.get("response", "")

    # Parse threat level
    threat_level = "UNKNOWN"
    for line in response_text.splitlines():
        if "THREAT LEVEL:" in line.upper():
            threat_level = line.split(":", 1)[-1].strip()
            break

    token_usage = {
        "prompt_tokens":     result.get("prompt_eval_count", 0),
        "completion_tokens": result.get("eval_count", 0),
        "total_tokens":      result.get("prompt_eval_count", 0) + result.get("eval_count", 0),
    }

    return JSONResponse({
        "report_id":   f"SURV-{datetime.utcnow().strftime('%Y%m%d')}-{str(uuid.uuid4())[:4].upper()}",
        "threat_level": threat_level,
        "analysis":    response_text,
        "token_usage": token_usage,
        "model":       result.get("model", os.getenv("OLLAMA_MODEL")),
        "region":      region,
    })
