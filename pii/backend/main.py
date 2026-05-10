"""
PII Masking Demo — Slim Backend
FastAPI → Ollama (host) → VL model

The original demo compared TinyLlama (base) vs Qwen2.5-32B (fine-tuned).
In the slim version, we simulate that comparison by calling Ollama twice:
  - "Base" call: minimal system prompt, generic model behavior
  - "Fine-tuned" call: detailed PII-specialist system prompt

This preserves the demo narrative (fine-tuning dramatically improves accuracy)
while routing both calls to the same Ollama model.

If you later want to load a genuinely fine-tuned GGUF into Ollama as a second
named model, swap OLLAMA_MODEL_FINETUNED to that model name in docker-compose.yml.
"""

import os
import re
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from backend.ollama_client import generate, health as ollama_health

app = FastAPI(title="PII Masking Demo — Slim")

app.mount("/static", StaticFiles(directory="frontend"), name="static")

# Second model name for "fine-tuned" side — defaults to same model with enhanced prompt
OLLAMA_MODEL_BASE      = os.getenv("OLLAMA_MODEL_BASE",      os.getenv("OLLAMA_MODEL", "qwen2.5vl:7b"))
OLLAMA_MODEL_FINETUNED = os.getenv("OLLAMA_MODEL_FINETUNED", os.getenv("OLLAMA_MODEL", "qwen2.5vl:7b"))


@app.get("/")
async def root():
    return FileResponse("frontend/index.html")


@app.get("/api/health")
async def health():
    ollama_status = await ollama_health()
    return {
        "status":             "ok" if ollama_status["ollama_reachable"] else "degraded",
        "backend":            "ollama-slim",
        "model_base":         OLLAMA_MODEL_BASE,
        "model_finetuned":    OLLAMA_MODEL_FINETUNED,
        **ollama_status,
    }


class PIIRequest(BaseModel):
    text: str


@app.post("/api/process")
async def process_pii(req: PIIRequest):
    """
    Run text through both base and fine-tuned simulation,
    return both results for side-by-side comparison.
    """

    # ── Base model prompt (generic, poor PII detection) ───────────────────
    base_prompt = f"""Please help me with this text: {req.text}

Identify any personal information and replace it with [REDACTED]."""

    # ── Fine-tuned model prompt (PII specialist, comprehensive) ───────────
    finetuned_prompt = f"""You are a specialized PII (Personally Identifiable Information) detection and masking system.
Your task is to identify and mask ALL PII in the following text.

PII categories to detect and mask:
- Names (first, last, full) → [NAME]
- Email addresses → [EMAIL]
- Phone numbers (any format) → [PHONE]
- Physical addresses (street, city, state, zip) → [ADDRESS]
- Social Security Numbers → [SSN]
- Credit card numbers → [CREDIT_CARD]
- Date of birth → [DOB]
- Medical record numbers → [MEDICAL_ID]
- Driver's license numbers → [DL_NUMBER]
- Passport numbers → [PASSPORT]
- IP addresses → [IP_ADDRESS]
- Account numbers → [ACCOUNT_NUMBER]

Rules:
1. Replace ONLY the PII with the category tag — preserve all surrounding text exactly
2. Do not miss any instance of PII, even partial matches
3. Do not add commentary, explanations, or formatting — output only the masked text

INPUT TEXT:
{req.text}

MASKED OUTPUT:"""

    import httpx

    OLLAMA_HOST = os.getenv("OLLAMA_HOST", "http://host-gateway:11434")
    TIMEOUT = 60.0

    async def call_model(model: str, prompt: str) -> dict:
        payload = {"model": model, "prompt": prompt, "stream": False}
        async with httpx.AsyncClient(timeout=TIMEOUT) as client:
            r = await client.post(f"{OLLAMA_HOST}/api/generate", json=payload)
            r.raise_for_status()
            return r.json()

    try:
        base_result      = await call_model(OLLAMA_MODEL_BASE,      base_prompt)
        finetuned_result = await call_model(OLLAMA_MODEL_FINETUNED, finetuned_prompt)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Ollama error: {str(e)}")

    return JSONResponse({
        "original_text": req.text,
        "base_model": {
            "output":      base_result.get("response", ""),
            "model":       OLLAMA_MODEL_BASE,
            "token_usage": {
                "prompt_tokens":     base_result.get("prompt_eval_count", 0),
                "completion_tokens": base_result.get("eval_count", 0),
                "total_tokens":      base_result.get("prompt_eval_count", 0) + base_result.get("eval_count", 0),
            },
        },
        "finetuned_model": {
            "output":      finetuned_result.get("response", ""),
            "model":       OLLAMA_MODEL_FINETUNED,
            "token_usage": {
                "prompt_tokens":     finetuned_result.get("prompt_eval_count", 0),
                "completion_tokens": finetuned_result.get("eval_count", 0),
                "total_tokens":      finetuned_result.get("prompt_eval_count", 0) + finetuned_result.get("eval_count", 0),
            },
        },
    })


@app.get("/api/samples")
async def sample_texts():
    return {
        "samples": [
            {
                "label": "Employee Record",
                "text":  "John Smith (DOB: 03/15/1982) joined our team on January 5, 2020. "
                         "His SSN is 523-44-1892. Contact him at jsmith@acme.com or 555-238-9921. "
                         "Home address: 4421 Oak Tree Lane, Austin, TX 78701.",
            },
            {
                "label": "Medical Note",
                "text":  "Patient: Maria Gonzalez, MRN 00284712. DOB 09/22/1965. "
                         "Referred by Dr. Robert Chen. Insurance ID: BCB-992-44-1122. "
                         "Contact: maria.g@gmail.com, 512-874-2210.",
            },
            {
                "label": "Financial Record",
                "text":  "Account holder: David Kim. Account #: 8812-4499-2211-0033. "
                         "Routing: 021000021. DL: TX-DL-44928812. "
                         "Billing address: 8801 Research Blvd, Suite 200, Austin TX 78758.",
            },
        ]
    }
