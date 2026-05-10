"""
Medical AI Drug Interaction Demo
Slim backend: FastAPI → Ollama (host) → VL model

Drops: llama.cpp, Mixtral-8x7B weight mount, two-stage CUDA build
Keeps: simple + complex analysis modes, structured clinical output
"""

import os
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from backend.ollama_client import generate, health as ollama_health

app = FastAPI(title="Medical AI Drug Interaction — Slim")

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


# ── Request models ────────────────────────────────────────────────────────────
class SimpleInteractionRequest(BaseModel):
    drug1: str
    drug2: str


class ComplexInteractionRequest(BaseModel):
    medications: list[str]
    age: int | None = None
    conditions: list[str] = []
    lab_values: dict[str, str] = {}


# ── Simple two-drug interaction ───────────────────────────────────────────────
@app.post("/api/simple_interaction")
async def simple_interaction(req: SimpleInteractionRequest):
    prompt = f"""You are a clinical pharmacist AI providing drug interaction analysis.
Analyze the interaction between {req.drug1} and {req.drug2}.

Respond with this exact structure:

INTERACTION SEVERITY: [CONTRAINDICATED / MAJOR / MODERATE / MINOR / NONE]

CLINICAL MECHANISM:
[Explain the pharmacokinetic or pharmacodynamic mechanism in 2-3 sentences]

CLINICAL SIGNIFICANCE:
[Describe the patient risk and how commonly this interaction occurs]

MONITORING RECOMMENDATIONS:
[Specific parameters to monitor, frequency, and target values]

ALTERNATIVE MEDICATIONS:
[List 2-3 alternatives for one or both drugs that avoid this interaction]

REFERENCES: [e.g., FDA label, clinical guidelines — cite by name, not URL]"""

    try:
        result = await generate(prompt)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Ollama error: {str(e)}")

    token_usage = {
        "prompt_tokens":     result.get("prompt_eval_count", 0),
        "completion_tokens": result.get("eval_count", 0),
        "total_tokens":      result.get("prompt_eval_count", 0) + result.get("eval_count", 0),
    }

    return JSONResponse({
        "drug1":       req.drug1,
        "drug2":       req.drug2,
        "analysis":    result.get("response", ""),
        "token_usage": token_usage,
        "model":       result.get("model", os.getenv("OLLAMA_MODEL")),
    })


# ── Complex multi-drug patient case ──────────────────────────────────────────
@app.post("/api/complex_interaction")
async def complex_interaction(req: ComplexInteractionRequest):
    med_list  = ", ".join(req.medications)
    cond_list = ", ".join(req.conditions) if req.conditions else "None reported"
    labs      = "; ".join(f"{k}: {v}" for k, v in req.lab_values.items()) if req.lab_values else "Not provided"
    age_str   = str(req.age) if req.age else "Not provided"

    prompt = f"""You are a clinical pharmacist AI performing polypharmacy risk assessment.

PATIENT PROFILE:
Age: {age_str}
Medications: {med_list}
Medical Conditions: {cond_list}
Lab Values: {labs}

Perform a comprehensive drug interaction analysis. Respond with this exact structure:

RISK SUMMARY: [Overall risk level: HIGH / MODERATE / LOW]

PRIORITIZED DRUG-DRUG INTERACTIONS:
[List each interaction pair, severity, and brief clinical note — prioritize by severity]

CLINICAL ACTION ITEMS:
1. [Most urgent action]
2. [Second action]
3. [Additional actions as needed]

MONITORING PLAN:
[Specific labs, vitals, and clinical signs to monitor with frequency]

PHARMACIST NOTES:
[Any age-related, renal/hepatic dosing concerns, or condition-specific flags]"""

    try:
        result = await generate(prompt)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Ollama error: {str(e)}")

    token_usage = {
        "prompt_tokens":     result.get("prompt_eval_count", 0),
        "completion_tokens": result.get("eval_count", 0),
        "total_tokens":      result.get("prompt_eval_count", 0) + result.get("eval_count", 0),
    }

    return JSONResponse({
        "medications": req.medications,
        "analysis":    result.get("response", ""),
        "token_usage": token_usage,
        "model":       result.get("model", os.getenv("OLLAMA_MODEL")),
    })


# ── Sample queries for demo use ───────────────────────────────────────────────
@app.get("/api/sample_queries")
async def sample_queries():
    return {
        "simple": [
            {"drug1": "warfarin", "drug2": "aspirin"},
            {"drug1": "metformin", "drug2": "iodinated contrast"},
            {"drug1": "fluoxetine", "drug2": "tramadol"},
            {"drug1": "lisinopril", "drug2": "potassium chloride"},
        ],
        "complex": {
            "medications": ["warfarin", "aspirin", "omeprazole", "metoprolol", "amlodipine"],
            "age": 78,
            "conditions": ["atrial fibrillation", "hypertension", "GERD"],
            "lab_values": {"INR": "3.2", "CrCl": "45 mL/min"},
        },
    }
