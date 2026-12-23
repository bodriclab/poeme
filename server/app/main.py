"""Poème — petit serveur pour les amis (FastAPI + SQLite).

Comptes par pseudo + code d'invitation (pas d'email), fil d'activité, série de jours,
classement, défis, commentaires de poèmes générés par IA (Gemini, mis en cache).
"""
import logging
import os
import re
import secrets
from datetime import date, datetime, timedelta, timezone
from typing import Literal, Optional
from zoneinfo import ZoneInfo

from fastapi import Depends, FastAPI, Header, HTTPException, Query
from pydantic import BaseModel, Field

from . import ai
from .db import connect, init_db

VERSION = "0.3.0"
log = logging.getLogger("poeme")
TZ = ZoneInfo(os.environ.get("TZ", "Europe/Paris"))
MAX_USERS = int(os.environ.get("MAX_USERS", "10"))
PSEUDO_RE = re.compile(r"^[\w][\w .\-]{1,23}$", re.UNICODE)

app = FastAPI(title="Poème", version=VERSION)


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def today() -> date:
    return datetime.now(TZ).date()


@app.on_event("startup")
def startup() -> None:
    init_db()
    with connect() as c:
        row = c.execute("SELECT value FROM settings WHERE key='invite_code'").fetchone()
        if not row:
            code = os.environ.get("INVITE_CODE") or secrets.token_urlsafe(6).replace("_", "x").replace("-", "y")
            c.execute("INSERT INTO settings(key,value) VALUES('invite_code',?)", (code,))
        elif os.environ.get("INVITE_CODE") and row["value"] != os.environ["INVITE_CODE"]:
            c.execute("UPDATE settings SET value=? WHERE key='invite_code'", (os.environ["INVITE_CODE"],))
    with connect() as c:
        code = c.execute("SELECT value FROM settings WHERE key='invite_code'").fetchone()["value"]
    log.warning("Code d'invitation : %s", code)
    print(f"[poeme] Code d'invitation : {code}", flush=True)


# ---------------------------------------------------------------- auth

def current_user(authorization: Optional[str] = Header(default=None)):
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "Jeton manquant")
    token = authorization[7:].strip()
    with connect() as c:
        row = c.execute("SELECT * FROM users WHERE token=?", (token,)).fetchone()
    if not row:
        raise HTTPException(401, "Jeton invalide")
    return dict(row)


def admin_pseudo() -> str:
    return (os.environ.get("ADMIN_PSEUDO") or "Cédric").strip()


def is_admin(pseudo: str) -> bool:
    """Le compte administrateur est celui dont le pseudo est ADMIN_PSEUDO (sans tenir compte de la casse)."""
    return pseudo.strip().casefold() == admin_pseudo().casefold()


def admin_user(user=Depends(current_user)):
    if not is_admin(user["pseudo"]):
        raise HTTPException(403, "Réservé à l'administrateur")
    return user


def invite_code() -> str:
    with connect() as c:
        return c.execute("SELECT value FROM settings WHERE key='invite_code'").fetchone()["value"]


# ---------------------------------------------------------------- models

class RegisterIn(BaseModel):
    pseudo: str
    invite_code: str


class Stats(BaseModel):
    poems_count: int = Field(ge=0, le=100000)
    known_count: int = Field(default=0, ge=0, le=100000)
    verses: int = Field(default=0, ge=0, le=10_000_000)
    words: int = Field(default=0, ge=0, le=100_000_000)
    score: float = Field(default=0, ge=0, le=100_000_000)


class EventIn(BaseModel):
    client_id: str = Field(min_length=1, max_length=64)
    type: Literal["learned", "known", "review"]
    poem_key: str = Field(max_length=300)
    poem_title: str = Field(max_length=300)
    poet: str = Field(default="", max_length=200)
    rating: Optional[Literal["rate", "difficile", "bien", "parfait"]] = None
    day: str = Field(pattern=r"^\d{4}-\d{2}-\d{2}$")


class SyncIn(BaseModel):
    stats: Optional[Stats] = None
    events: list[EventIn] = Field(default_factory=list, max_length=500)


class PoemStateIn(BaseModel):
    poem_key: str = Field(min_length=1, max_length=300)
    title: str = Field(default="", max_length=300)
    poet: str = Field(default="", max_length=200)
    collection: str = Field(default="", max_length=200)
    status: Literal["queued", "learned", "known"]


class SyncIn(BaseModel):
    stats: Optional[Stats] = None
    events: list[EventIn] = Field(default_factory=list, max_length=500)
    # v0.3 : liste complète des poèmes de l'utilisateur avec leur statut (absente des anciennes applis)
    poems: Optional[list[PoemStateIn]] = Field(default=None, max_length=5000)


class SuggestIn(BaseModel):
    to: str
    poem_key: str = Field(min_length=1, max_length=300)
    poem_title: str = Field(min_length=1, max_length=300)
    poet: str = Field(default="", max_length=200)
    collection: str = Field(default="", max_length=200)


class ChallengeIn(BaseModel):
    to: str
    kind: Literal["learn_poem", "most_reviews"]
    days: int = Field(ge=1, le=60)
    poem_key: Optional[str] = Field(default=None, max_length=300)
    poem_title: Optional[str] = Field(default=None, max_length=300)
    poet: Optional[str] = Field(default=None, max_length=200)


class CommentIn(BaseModel):
    poem_key: str = Field(max_length=300)
    title: str = Field(max_length=300)
    poet: str = Field(default="", max_length=200)
    collection: str = Field(default="", max_length=200)
    excerpt: str = Field(default="", max_length=4000)


# ---------------------------------------------------------------- helpers

def streak_for(c, user_id: int) -> int:
    rows = c.execute(
        "SELECT DISTINCT day FROM events WHERE user_id=? AND type IN ('learned','review') ORDER BY day DESC LIMIT 400",
        (user_id,),
    ).fetchall()
    days = {date.fromisoformat(r["day"]) for r in rows}
    d = today()
    if d not in days:
        d -= timedelta(days=1)
    n = 0
    while d in days:
        n += 1
        d -= timedelta(days=1)
    return n


def reviews_week(c, user_id: int) -> int:
    since = (today() - timedelta(days=6)).isoformat()
    return c.execute(
        "SELECT COUNT(*) n FROM events WHERE user_id=? AND type='review' AND day>=?", (user_id, since)
    ).fetchone()["n"]


# Grades (identiques à ceux de l'appli) : (seuil en gemmes, nom). Gemmes = score arrondi.
GRADES = [
    (0, "Apprenti"), (10, "Récitant"), (40, "Lettré"), (100, "Rhapsode"), (220, "Aède"),
    (450, "Maître"), (800, "Grand Maître"), (1300, "Poète"), (2000, "Immortel"), (3000, "Légende"),
]


def grade_info(gems: int) -> dict:
    idx = max(i for i, (t, _) in enumerate(GRADES) if gems >= t)
    nxt = GRADES[idx + 1] if idx + 1 < len(GRADES) else None
    return {
        "grade_index": idx, "grade": GRADES[idx][1],
        "next_grade": nxt[1] if nxt else None, "next_grade_at": nxt[0] if nxt else None,
    }


def recent_poems(c, user_id: int, limit: int = 5) -> list[dict]:
    rows = c.execute(
        "SELECT type, poem_key, poem_title, poet, day FROM events WHERE user_id=? AND type IN ('learned','known')"
        " ORDER BY id DESC LIMIT ?", (user_id, limit),
    ).fetchall()
    return [dict(r) for r in rows]


def public_user(c, u: dict) -> dict:
    gems = int(round(u["score"]))
    return {
        "gems": gems,
        **grade_info(gems),
        "recent": recent_poems(c, u["id"], 5),
        "pseudo": u["pseudo"],
        "poems_count": u["poems_count"],
        "known_count": u["known_count"],
        "verses": u["verses"],
        "words": u["words"],
        "score": round(u["score"], 1),
        "streak": streak_for(c, u["id"]),
        "reviews_week": reviews_week(c, u["id"]),
    }


# ---------------------------------------------------------------- routes

@app.get("/api/health")
def health():
    return {"ok": True, "version": VERSION, "ai": bool(os.environ.get("GEMINI_API_KEY"))}


@app.post("/api/register")
def register(body: RegisterIn):
    pseudo = body.pseudo.strip()
    if not PSEUDO_RE.match(pseudo):
        raise HTTPException(422, "Pseudo invalide (2 à 24 caractères : lettres, chiffres, espace, . - _)")
    if not secrets.compare_digest(body.invite_code.strip(), invite_code()):
        raise HTTPException(403, "Code d'invitation incorrect")
    with connect() as c:
        n = c.execute("SELECT COUNT(*) n FROM users").fetchone()["n"]
        if n >= MAX_USERS:
            raise HTTPException(403, f"Le serveur est complet ({MAX_USERS} personnes maximum)")
        if c.execute("SELECT 1 FROM users WHERE pseudo=?", (pseudo,)).fetchone():
            raise HTTPException(409, "Ce pseudo est déjà pris")
        token = secrets.token_urlsafe(32)
        c.execute("INSERT INTO users(pseudo, token, created_at) VALUES(?,?,?)", (pseudo, token, now_iso()))
        u = dict(c.execute("SELECT * FROM users WHERE pseudo=?", (pseudo,)).fetchone())
        return {"token": token, "user": public_user(c, u)}


@app.get("/api/me")
def me(user=Depends(current_user)):
    with connect() as c:
        return {**public_user(c, user), "invite_code": invite_code(), "is_admin": is_admin(user["pseudo"])}


@app.post("/api/sync")
def sync(body: SyncIn, user=Depends(current_user)):
    accepted = 0
    with connect() as c:
        for e in body.events:
            try:
                date.fromisoformat(e.day)
            except ValueError:
                continue
            cur = c.execute(
                "INSERT OR IGNORE INTO events(user_id,client_id,type,poem_key,poem_title,poet,rating,day,created_at)"
                " VALUES(?,?,?,?,?,?,?,?,?)",
                (user["id"], e.client_id, e.type, e.poem_key, e.poem_title, e.poet, e.rating, e.day, now_iso()),
            )
            accepted += cur.rowcount
        if body.poems is not None:
            c.execute("DELETE FROM user_poems WHERE user_id=?", (user["id"],))
            ts = now_iso()
            for p in body.poems:
                c.execute(
                    "INSERT OR REPLACE INTO user_poems(user_id,poem_key,title,poet,collection,status,updated_at) VALUES(?,?,?,?,?,?,?)",
                    (user["id"], p.poem_key, p.title or p.poem_key, p.poet, p.collection, p.status, ts),
                )
            c.execute("INSERT OR REPLACE INTO poem_shares(user_id,updated_at) VALUES(?,?)", (user["id"], ts))
        if body.stats:
            s = body.stats
            c.execute(
                "UPDATE users SET poems_count=?, known_count=?, verses=?, words=?, score=?, stats_updated_at=? WHERE id=?",
                (s.poems_count, s.known_count, s.verses, s.words, s.score, now_iso(), user["id"]),
            )
        u = dict(c.execute("SELECT * FROM users WHERE id=?", (user["id"],)).fetchone())
        return {"ok": True, "accepted": accepted, "me": public_user(c, u)}


@app.get("/api/feed")
def feed(limit: int = Query(50, ge=1, le=200), user=Depends(current_user)):
    with connect() as c:
        rows = c.execute(
            "SELECT e.type, e.poem_key, e.poem_title, e.poet, e.rating, e.day, e.created_at, u.pseudo"
            " FROM events e JOIN users u ON u.id=e.user_id"
            " WHERE e.type IN ('learned','review') ORDER BY e.id DESC LIMIT ?",
            (limit,),
        ).fetchall()
    return [dict(r) for r in rows]


@app.get("/api/friends/{pseudo}")
def friend_detail(pseudo: str, user=Depends(current_user)):
    """Fiche détaillée d'un ami : stats, grade, derniers poèmes, activité récente."""
    with connect() as c:
        row = c.execute("SELECT * FROM users WHERE pseudo=?", (pseudo.strip(),)).fetchone()
        if not row:
            raise HTTPException(404, "Ami introuvable")
        u = dict(row)
        out = public_user(c, u)
        out["recent"] = recent_poems(c, u["id"], 10)
        out["joined"] = u["created_at"]
        out["activity"] = [dict(r) for r in c.execute(
            "SELECT type, poem_title, poet, rating, day FROM events WHERE user_id=? AND type IN ('learned','review','known')"
            " ORDER BY id DESC LIMIT 15", (u["id"],)).fetchall()]
        shared = c.execute("SELECT updated_at FROM poem_shares WHERE user_id=?", (u["id"],)).fetchone()
        if shared:
            out["poems_shared"] = True
            out["poems_updated_at"] = shared["updated_at"]
            out["poems"] = [dict(r) for r in c.execute(
                "SELECT poem_key, title AS poem_title, poet, collection, status, updated_at FROM user_poems WHERE user_id=?"
                " ORDER BY CASE status WHEN 'queued' THEN 0 WHEN 'learned' THEN 1 ELSE 2 END, title COLLATE NOCASE",
                (u["id"],)).fetchall()]
        else:
            # ancienne appli : on ne connaît que les poèmes appris / déjà connus, via les événements
            out["poems_shared"] = False
            out["poems_updated_at"] = None
            rows = c.execute(
                "SELECT poem_key, poem_title, poet, type, day FROM events WHERE user_id=? AND type IN ('learned','known') ORDER BY id",
                (u["id"],)).fetchall()
            seen = {}
            for r in rows:
                seen[r["poem_key"]] = {"poem_key": r["poem_key"], "poem_title": r["poem_title"], "poet": r["poet"],
                                       "collection": "", "status": r["type"], "updated_at": None}
            out["poems"] = sorted(seen.values(), key=lambda x: (x["status"] != "learned", x["poem_title"].lower()))
        out["days_active"] = c.execute(
            "SELECT COUNT(DISTINCT day) n FROM events WHERE user_id=?", (u["id"],)).fetchone()["n"]
        return out


@app.get("/api/leaderboard")
def leaderboard(user=Depends(current_user)):
    with connect() as c:
        users = [dict(r) for r in c.execute("SELECT * FROM users").fetchall()]
        board = [public_user(c, u) for u in users]
    board.sort(key=lambda x: (-x["score"], -x["poems_count"], x["pseudo"].lower()))
    for i, row in enumerate(board, 1):
        row["rank"] = i
    return board


# ---------------------------------------------------------------- challenges

def _count(c, uid: int, type_: str, start: str, end: str) -> int:
    return c.execute(
        "SELECT COUNT(*) n FROM events WHERE user_id=? AND type=? AND day>=? AND day<=?", (uid, type_, start, end)
    ).fetchone()["n"]


def challenge_view(c, ch, me_id: int) -> dict:
    ch = dict(ch)
    names = {r["id"]: r["pseudo"] for r in c.execute("SELECT id,pseudo FROM users").fetchall()}
    out = {
        "id": ch["id"], "kind": ch["kind"], "from": names.get(ch["from_user"]), "to": names.get(ch["to_user"]),
        "poem_key": ch["poem_key"], "poem_title": ch["poem_title"], "poet": ch["poet"], "days": ch["days"],
        "created_at": ch["created_at"], "start_day": ch["start_day"], "end_day": ch["end_day"],
        "status": ch["status"], "winner": None, "progress": None, "days_left": None,
        "mine": me_id in (ch["from_user"], ch["to_user"]),
        "can_answer": ch["status"] == "pending" and ch["to_user"] == me_id,
    }
    if ch["status"] == "pending":
        age = datetime.now(timezone.utc) - datetime.fromisoformat(ch["created_at"].replace("Z", "+00:00"))
        if age > timedelta(days=7):
            out["status"] = "expired"
            out["can_answer"] = False
        return out
    if ch["status"] != "active":
        return out
    start, end = ch["start_day"], ch["end_day"]
    t = today().isoformat()
    finished = t > end
    out["days_left"] = max(0, (date.fromisoformat(end) - today()).days + 1) if not finished else 0
    a, b = ch["from_user"], ch["to_user"]
    if ch["kind"] == "most_reviews":
        pa, pb = _count(c, a, "review", start, end), _count(c, b, "review", start, end)
        out["progress"] = {names[a]: pa, names[b]: pb}
        if finished:
            out["status"] = "finished"
            out["winner"] = names[a] if pa > pb else names[b] if pb > pa else "draw"
    else:  # learn_poem : premier qui apprend le poème dans la période
        firsts = {}
        for uid in (a, b):
            r = c.execute(
                "SELECT MIN(id) i, MIN(created_at) at FROM events WHERE user_id=? AND type='learned' AND poem_key=?"
                " AND day>=? AND day<=?", (uid, ch["poem_key"], start, end),
            ).fetchone()
            firsts[uid] = (r["i"], r["at"]) if r["i"] else None
        out["progress"] = {names[a]: 1 if firsts[a] else 0, names[b]: 1 if firsts[b] else 0}
        done = [(v[1], uid) for uid, v in firsts.items() if v]
        if done:
            out["status"] = "finished"
            out["winner"] = names[min(done)[1]]
        elif finished:
            out["status"] = "finished"
            out["winner"] = None
    return out


@app.get("/api/challenges")
def list_challenges(user=Depends(current_user)):
    with connect() as c:
        rows = c.execute(
            "SELECT * FROM challenges WHERE from_user=? OR to_user=? ORDER BY id DESC LIMIT 100", (user["id"], user["id"])
        ).fetchall()
        return [challenge_view(c, r, user["id"]) for r in rows]


@app.post("/api/challenges")
def create_challenge(body: ChallengeIn, user=Depends(current_user)):
    if body.kind == "learn_poem" and not (body.poem_key and body.poem_title):
        raise HTTPException(422, "Choisis un poème pour ce défi")
    with connect() as c:
        to = c.execute("SELECT * FROM users WHERE pseudo=?", (body.to.strip(),)).fetchone()
        if not to:
            raise HTTPException(404, "Ami introuvable")
        if to["id"] == user["id"]:
            raise HTTPException(422, "Tu ne peux pas te défier toi-même")
        cur = c.execute(
            "INSERT INTO challenges(from_user,to_user,kind,poem_key,poem_title,poet,days,status,created_at)"
            " VALUES(?,?,?,?,?,?,?,'pending',?)",
            (user["id"], to["id"], body.kind, body.poem_key, body.poem_title, body.poet, body.days, now_iso()),
        )
        row = c.execute("SELECT * FROM challenges WHERE id=?", (cur.lastrowid,)).fetchone()
        return challenge_view(c, row, user["id"])


def _answer(cid: int, user, accept: bool):
    with connect() as c:
        ch = c.execute("SELECT * FROM challenges WHERE id=?", (cid,)).fetchone()
        if not ch:
            raise HTTPException(404, "Défi introuvable")
        if ch["to_user"] != user["id"]:
            raise HTTPException(403, "Ce défi ne t'est pas adressé")
        if ch["status"] != "pending":
            raise HTTPException(409, "Ce défi a déjà reçu une réponse")
        if challenge_view(c, ch, user["id"])["status"] == "expired":
            raise HTTPException(410, "Ce défi a expiré")
        if accept:
            start = today()
            end = start + timedelta(days=ch["days"] - 1)
            c.execute("UPDATE challenges SET status='active', start_day=?, end_day=? WHERE id=?",
                      (start.isoformat(), end.isoformat(), cid))
        else:
            c.execute("UPDATE challenges SET status='declined' WHERE id=?", (cid,))
        row = c.execute("SELECT * FROM challenges WHERE id=?", (cid,)).fetchone()
        return challenge_view(c, row, user["id"])


@app.post("/api/challenges/{cid}/accept")
def accept(cid: int, user=Depends(current_user)):
    return _answer(cid, user, True)


@app.post("/api/challenges/{cid}/decline")
def decline(cid: int, user=Depends(current_user)):
    return _answer(cid, user, False)


# ---------------------------------------------------------------- administration

def _last_activity(c, u: dict) -> Optional[str]:
    """Dernière trace d'activité : dernier événement reçu ou dernière synchro des stats."""
    ev = c.execute("SELECT MAX(created_at) m FROM events WHERE user_id=?", (u["id"],)).fetchone()["m"]
    cands = [x for x in (ev, u["stats_updated_at"]) if x]
    return max(cands) if cands else None


@app.get("/api/admin/users")
def admin_list_users(admin=Depends(admin_user)):
    with connect() as c:
        users = [dict(r) for r in c.execute("SELECT * FROM users ORDER BY id").fetchall()]
        out = []
        for u in users:
            out.append({
                "pseudo": u["pseudo"],
                "created_at": u["created_at"],
                "last_activity": _last_activity(c, u),
                "poems_count": u["poems_count"],
                "known_count": u["known_count"],
                "score": round(u["score"], 1),
                "gems": int(round(u["score"])),
                "events_count": c.execute("SELECT COUNT(*) n FROM events WHERE user_id=?", (u["id"],)).fetchone()["n"],
                "is_admin": is_admin(u["pseudo"]),
            })
    return out


@app.delete("/api/admin/users/{pseudo}")
def admin_delete_user(pseudo: str, admin=Depends(admin_user)):
    """Supprime un compte et ses données liées (événements, défis envoyés ou reçus)."""
    with connect() as c:
        row = c.execute("SELECT * FROM users WHERE pseudo=?", (pseudo.strip(),)).fetchone()
        if not row:  # NOCASE de SQLite ne gère que l'ASCII : comparaison Unicode en Python
            key = pseudo.strip().casefold()
            row = next((r for r in c.execute("SELECT * FROM users").fetchall() if r["pseudo"].casefold() == key), None)
        if not row:
            raise HTTPException(404, "Compte introuvable")
        u = dict(row)
        if u["id"] == admin["id"] or is_admin(u["pseudo"]):
            raise HTTPException(400, "L'administrateur ne peut pas supprimer son propre compte")
        ev = c.execute("DELETE FROM events WHERE user_id=?", (u["id"],)).rowcount
        ch = c.execute("DELETE FROM challenges WHERE from_user=? OR to_user=?", (u["id"], u["id"])).rowcount
        c.execute("DELETE FROM user_poems WHERE user_id=?", (u["id"],))
        c.execute("DELETE FROM poem_shares WHERE user_id=?", (u["id"],))
        c.execute("DELETE FROM poem_suggestions WHERE from_user=? OR to_user=?", (u["id"], u["id"]))
        c.execute("DELETE FROM users WHERE id=?", (u["id"],))
    log.warning("Compte supprimé par l'administrateur : %s", u["pseudo"])
    return {"ok": True, "deleted": u["pseudo"], "events_deleted": ev, "challenges_deleted": ch}


# ---------------------------------------------------------------- poèmes des amis et suggestions de poèmes

@app.get("/api/poems/friends")
def friends_poems(user=Depends(current_user)):
    """Poèmes des autres utilisateurs (statut), pour signaler dans les suggestions qu'un ami apprend un poème."""
    with connect() as c:
        names = {r["id"]: r["pseudo"] for r in c.execute("SELECT id,pseudo FROM users").fetchall()}
        shared = {r["user_id"] for r in c.execute("SELECT user_id FROM poem_shares").fetchall()}
        out = []
        seen = set()
        for r in c.execute("SELECT user_id, poem_key, title, poet, status FROM user_poems").fetchall():
            if r["user_id"] == user["id"] or r["user_id"] not in names:
                continue
            seen.add((r["user_id"], r["poem_key"]))
            out.append({"pseudo": names[r["user_id"]], "poem_key": r["poem_key"], "poem_title": r["title"],
                        "poet": r["poet"], "status": r["status"]})
        # amis avec une ancienne appli : seulement ce que disent les événements (appris / déjà connu)
        for r in c.execute(
            "SELECT user_id, poem_key, poem_title, poet, type FROM events WHERE type IN ('learned','known') ORDER BY id"
        ).fetchall():
            uid = r["user_id"]
            if uid == user["id"] or uid in shared or uid not in names or (uid, r["poem_key"]) in seen:
                continue
            seen.add((uid, r["poem_key"]))
            out.append({"pseudo": names[uid], "poem_key": r["poem_key"], "poem_title": r["poem_title"],
                        "poet": r["poet"], "status": r["type"]})
    return out


def suggestion_view(c, r, names) -> dict:
    return {"id": r["id"], "from": names.get(r["from_user"]), "to": names.get(r["to_user"]),
            "poem_key": r["poem_key"], "poem_title": r["poem_title"], "poet": r["poet"], "collection": r["collection"],
            "status": r["status"], "created_at": r["created_at"], "answered_at": r["answered_at"]}


@app.post("/api/poem-suggestions")
def suggest_poem(body: SuggestIn, user=Depends(current_user)):
    with connect() as c:
        to = c.execute("SELECT * FROM users WHERE pseudo=?", (body.to.strip(),)).fetchone()
        if not to:
            raise HTTPException(404, "Ami introuvable")
        if to["id"] == user["id"]:
            raise HTTPException(422, "Tu ne peux pas te suggérer un poème à toi-même")
        dup = c.execute(
            "SELECT id FROM poem_suggestions WHERE from_user=? AND to_user=? AND poem_key=? AND status='pending'",
            (user["id"], to["id"], body.poem_key)).fetchone()
        names = {r["id"]: r["pseudo"] for r in c.execute("SELECT id,pseudo FROM users").fetchall()}
        if dup:
            r = c.execute("SELECT * FROM poem_suggestions WHERE id=?", (dup["id"],)).fetchone()
            return {**suggestion_view(c, r, names), "duplicate": True}
        cur = c.execute(
            "INSERT INTO poem_suggestions(from_user,to_user,poem_key,poem_title,poet,collection,status,created_at)"
            " VALUES(?,?,?,?,?,?,'pending',?)",
            (user["id"], to["id"], body.poem_key, body.poem_title, body.poet, body.collection, now_iso()))
        r = c.execute("SELECT * FROM poem_suggestions WHERE id=?", (cur.lastrowid,)).fetchone()
        return {**suggestion_view(c, r, names), "duplicate": False}


@app.get("/api/poem-suggestions")
def list_poem_suggestions(user=Depends(current_user)):
    """Suggestions reçues et envoyées par l'utilisateur (les plus récentes d'abord)."""
    with connect() as c:
        names = {r["id"]: r["pseudo"] for r in c.execute("SELECT id,pseudo FROM users").fetchall()}
        rows = c.execute(
            "SELECT * FROM poem_suggestions WHERE from_user=? OR to_user=? ORDER BY id DESC LIMIT 200",
            (user["id"], user["id"])).fetchall()
        items = [suggestion_view(c, r, names) for r in rows]
    return {
        "received": [x for x, r in zip(items, rows) if r["to_user"] == user["id"]],
        "sent": [x for x, r in zip(items, rows) if r["from_user"] == user["id"]],
    }


def _answer_suggestion(sid: int, user, accept: bool) -> dict:
    with connect() as c:
        r = c.execute("SELECT * FROM poem_suggestions WHERE id=?", (sid,)).fetchone()
        if not r or user["id"] not in (r["from_user"], r["to_user"]):
            raise HTTPException(404, "Suggestion introuvable")
        if r["to_user"] != user["id"]:
            raise HTTPException(403, "Seul le destinataire peut répondre")
        if r["status"] != "pending":
            raise HTTPException(409, "Cette suggestion a déjà reçu une réponse")
        c.execute("UPDATE poem_suggestions SET status=?, answered_at=? WHERE id=?",
                  ("accepted" if accept else "declined", now_iso(), sid))
        r = c.execute("SELECT * FROM poem_suggestions WHERE id=?", (sid,)).fetchone()
        names = {x["id"]: x["pseudo"] for x in c.execute("SELECT id,pseudo FROM users").fetchall()}
        return suggestion_view(c, r, names)


@app.post("/api/poem-suggestions/{sid}/accept")
def accept_suggestion(sid: int, user=Depends(current_user)):
    return _answer_suggestion(sid, user, True)


@app.post("/api/poem-suggestions/{sid}/decline")
def decline_suggestion(sid: int, user=Depends(current_user)):
    return _answer_suggestion(sid, user, False)


# ---------------------------------------------------------------- AI comments

def _comment_row(r) -> dict:
    import json
    return {"available": True, "context": r["context"], "figures": json.loads(r["figures"]),
            "ai": True, "model": r["model"]}


@app.get("/api/comment")
def get_comment(poem_key: str, user=Depends(current_user)):
    with connect() as c:
        r = c.execute("SELECT * FROM comments WHERE poem_key=?", (poem_key,)).fetchone()
    return _comment_row(r) if r else {"available": False}


@app.post("/api/comment")
async def make_comment(body: CommentIn, user=Depends(current_user)):
    import json
    with connect() as c:
        r = c.execute("SELECT * FROM comments WHERE poem_key=?", (body.poem_key,)).fetchone()
    if r:
        return {**_comment_row(r), "cached": True}
    res = await ai.generate_comment(body.title, body.poet, body.collection, body.excerpt)
    if not res:
        return {"available": False, "reason": "ia_indisponible"}
    data, model = res
    with connect() as c:
        c.execute(
            "INSERT OR REPLACE INTO comments(poem_key,context,figures,model,created_at) VALUES(?,?,?,?,?)",
            (body.poem_key, data["context"], json.dumps(data["figures"], ensure_ascii=False), model, now_iso()),
        )
        r = c.execute("SELECT * FROM comments WHERE poem_key=?", (body.poem_key,)).fetchone()
    return {**_comment_row(r), "cached": False}
