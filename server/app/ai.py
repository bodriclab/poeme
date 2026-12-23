"""AI comment generation (Gemini). Cached in SQLite by the caller.

If GEMINI_API_KEY is absent or the call fails, returns None (graceful fallback)."""
import asyncio
import json
import logging
import os
import re

import httpx

log = logging.getLogger("poeme.ai")

PROMPT = """Tu es un professeur de lettres. Voici un poème classique de la langue française.
Titre : {title}
Poète : {poet}
Recueil : {collection}

Début du texte :
{excerpt}

Réponds UNIQUEMENT par un objet JSON de la forme :
{{"contexte": "2 à 3 phrases sur le contexte historique ou biographique et la raison d'être du poème",
  "figures": ["1 ou 2 remarques courtes (figure de style, forme, détail intéressant) en citant un vers ou une expression du poème"]}}
Sois factuel et prudent : si tu n'es pas sûr d'un fait (date, circonstance), ne l'invente pas. Français uniquement."""


DEFAULT_MODELS = ["gemini-flash-latest", "gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-3.8-flash", "gemini-2.5-flash"]


def _models() -> list[str]:
    first = os.environ.get("GEMINI_MODEL")
    return ([first] if first else []) + [m for m in DEFAULT_MODELS if m != first]


def parse_model_json(text: str) -> dict | None:
    text = text.strip()
    text = re.sub(r"^```(?:json)?|```$", "", text, flags=re.M).strip()
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        m = re.search(r"\{.*\}", text, re.S)
        if not m:
            return None
        try:
            data = json.loads(m.group(0))
        except json.JSONDecodeError:
            return None
    ctx = data.get("contexte") or data.get("context")
    figs = data.get("figures") or []
    if isinstance(figs, str):
        figs = [figs]
    if not isinstance(ctx, str) or not ctx.strip():
        return None
    figs = [str(f).strip() for f in figs if str(f).strip()][:2]
    return {"context": ctx.strip(), "figures": figs}


async def _discover_models(client: httpx.AsyncClient, key: str) -> list[str]:
    """Les noms de modèles changent avec le temps : en dernier recours, on interroge ListModels."""
    try:
        r = await client.get("https://generativelanguage.googleapis.com/v1beta/models", params={"key": key, "pageSize": 200})
        if r.status_code != 200:
            return []
        names = [m["name"].split("/")[-1] for m in r.json().get("models", [])
                 if "generateContent" in m.get("supportedGenerationMethods", []) and "flash" in m["name"]
                 and not any(x in m["name"] for x in ("image", "tts", "live", "audio", "thinking", "embedding"))]
        return sorted(names, key=lambda n: ("lite" not in n, n))[:4]
    except Exception:
        return []


async def _try_model(client: httpx.AsyncClient, key: str, model: str, body: dict) -> tuple[dict, str] | int | None:
    """Renvoie (commentaire, modèle) si OK, sinon le code HTTP d'échec (ou None si erreur réseau)."""
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    for attempt in range(2):
        try:
            r = await client.post(url, params={"key": key}, json=body)
        except Exception as e:  # réseau
            log.warning("Gemini %s failed: %s", model, type(e).__name__)
            return None
        if r.status_code == 503 and attempt == 0:  # forte demande : un 2e essai
            await asyncio.sleep(2)
            continue
        if r.status_code != 200:
            log.warning("Gemini %s -> HTTP %s", model, r.status_code)
            return r.status_code
        try:
            parts = r.json()["candidates"][0]["content"]["parts"]
            parsed = parse_model_json("".join(p.get("text", "") for p in parts if "thought" not in p))
        except Exception:
            parsed = None
        return (parsed, model) if parsed else 0
    return 503


async def generate_comment(title: str, poet: str, collection: str, excerpt: str) -> tuple[dict, str] | None:
    key = os.environ.get("GEMINI_API_KEY")
    if not key:
        return None
    prompt = PROMPT.format(title=title, poet=poet or "inconnu", collection=collection or "inconnu", excerpt=excerpt[:1500])
    body = {
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {"temperature": 0.3, "responseMimeType": "application/json"},
    }
    async with httpx.AsyncClient(timeout=25) as client:
        tried: set[str] = set()
        candidates = _models()
        discovered = False
        while candidates:
            model = candidates.pop(0)
            if model in tried:
                continue
            tried.add(model)
            res = await _try_model(client, key, model, body)
            if isinstance(res, tuple) and res[0]:
                return res
            if not candidates and not discovered:
                discovered = True
                candidates = await _discover_models(client, key)
    return None
