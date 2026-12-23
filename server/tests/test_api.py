import os
import tempfile

import pytest
from fastapi.testclient import TestClient

os.environ["POEME_DB"] = os.path.join(tempfile.mkdtemp(), "t.db")
os.environ["INVITE_CODE"] = "SECRET1"
os.environ.pop("GEMINI_API_KEY", None)

from app import db  # noqa: E402
db.DB_PATH = os.environ["POEME_DB"]
from app.main import app  # noqa: E402

today = __import__("app.main", fromlist=["today"]).today


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        yield c


def reg(client, pseudo, code="SECRET1"):
    return client.post("/api/register", json={"pseudo": pseudo, "invite_code": code})


def H(tok):
    return {"Authorization": f"Bearer {tok}"}


def ev(i, type_, poem="P1", rating=None, day=None):
    return {"client_id": f"c{i}", "type": type_, "poem_key": poem, "poem_title": poem, "poet": "X",
            "rating": rating, "day": day or today().isoformat()}


def test_health(client):
    r = client.get("/api/health").json()
    assert r["ok"] and r["ai"] is False


def test_register_rules(client):
    assert reg(client, "Pierre", "bad").status_code == 403
    assert reg(client, "x").status_code == 422
    r = reg(client, "Pierre")
    assert r.status_code == 200 and r.json()["token"]
    assert reg(client, "pierre").status_code == 409  # insensible à la casse
    assert client.get("/api/me").status_code == 401
    me = client.get("/api/me", headers=H(r.json()["token"])).json()
    assert me["pseudo"] == "Pierre" and me["invite_code"] == "SECRET1"


def test_sync_feed_leaderboard_streak(client):
    tp = reg(client, "Alice").json()["token"]
    tb = reg(client, "Bob").json()["token"]
    d1 = (today()).isoformat()
    evs = [ev(1, "learned", "Le Lac"), ev(2, "review", "Le Lac", "bien"),
           ev(3, "review", "Le Lac", "parfait", (today().replace(day=1)).isoformat()),
           ev(4, "known", "Le Cor")]
    r = client.post("/api/sync", headers=H(tp), json={"stats": {"poems_count": 2, "known_count": 1, "verses": 100,
                                                                "words": 700, "score": 55.5}, "events": evs})
    assert r.json()["accepted"] == 4
    # idempotent
    r = client.post("/api/sync", headers=H(tp), json={"events": evs})
    assert r.json()["accepted"] == 0
    client.post("/api/sync", headers=H(tb), json={"stats": {"poems_count": 3, "verses": 30, "words": 200, "score": 20}})
    lb = client.get("/api/leaderboard", headers=H(tb)).json()
    assert [x["pseudo"] for x in lb][:2] == ["Alice", "Bob"]
    assert lb[0]["rank"] == 1 and lb[0]["score"] == 55.5 and lb[0]["streak"] >= 1
    feed = client.get("/api/feed", headers=H(tb)).json()
    assert {f["type"] for f in feed} <= {"learned", "review"}  # pas de "known" dans le fil
    assert len(feed) == 3 and feed[0]["pseudo"] == "Alice"
    # v0.2 : gemmes, grade, derniers poèmes (champs ajoutés, anciens champs inchangés)
    assert lb[0]["gems"] == 56 and lb[0]["grade"] == "Lettré" and lb[0]["grade_index"] == 2
    assert lb[0]["next_grade"] == "Rhapsode" and lb[0]["next_grade_at"] == 100
    assert lb[1]["gems"] == 20 and lb[1]["grade"] == "Récitant" and lb[1]["recent"] == []
    assert [p["poem_title"] for p in lb[0]["recent"]] == ["Le Cor", "Le Lac"]
    d = client.get("/api/friends/alice", headers=H(tb)).json()
    assert d["pseudo"] == "Alice" and d["gems"] == 56 and d["poems_count"] == 2 and d["streak"] >= 1
    assert d["recent"][0]["type"] == "known" and len(d["activity"]) == 4 and d["days_active"] >= 1 and d["joined"]
    assert client.get("/api/friends/nobody", headers=H(tb)).status_code == 404
    assert client.get("/api/friends/alice").status_code == 401


def test_streak_consecutive(client):
    t = reg(client, "Carl").json()["token"]
    from datetime import timedelta
    evs = [ev(i, "review", "P", "bien", (today() - timedelta(days=i)).isoformat()) for i in range(4)]
    evs.append(ev(9, "review", "P", "bien", (today() - timedelta(days=6)).isoformat()))
    client.post("/api/sync", headers=H(t), json={"events": evs})
    me = client.get("/api/me", headers=H(t)).json()
    assert me["streak"] == 4
    assert me["reviews_week"] == 5


def test_challenges(client):
    ta = reg(client, "Dora").json()["token"]
    te = reg(client, "Eve").json()["token"]
    r = client.post("/api/challenges", headers=H(ta), json={"to": "Eve", "kind": "most_reviews", "days": 7})
    assert r.status_code == 200 and r.json()["status"] == "pending"
    cid = r.json()["id"]
    assert client.post(f"/api/challenges/{cid}/accept", headers=H(ta)).status_code == 403
    assert client.post("/api/challenges", headers=H(ta), json={"to": "Dora", "kind": "most_reviews", "days": 3}).status_code == 422
    assert client.post("/api/challenges", headers=H(ta), json={"to": "Eve", "kind": "learn_poem", "days": 3}).status_code == 422
    acc = client.post(f"/api/challenges/{cid}/accept", headers=H(te)).json()
    assert acc["status"] == "active" and acc["days_left"] == 7
    client.post("/api/sync", headers=H(te), json={"events": [ev(100, "review"), ev(101, "review")]})
    client.post("/api/sync", headers=H(ta), json={"events": [ev(102, "review")]})
    ch = client.get("/api/challenges", headers=H(ta)).json()[0]
    assert ch["progress"] == {"Dora": 1, "Eve": 2}

    r = client.post("/api/challenges", headers=H(te), json={"to": "Dora", "kind": "learn_poem", "days": 5,
                                                              "poem_key": "Le Lac", "poem_title": "Le Lac"})
    cid2 = r.json()["id"]
    client.post(f"/api/challenges/{cid2}/accept", headers=H(ta))
    client.post("/api/sync", headers=H(ta), json={"events": [ev(110, "learned", "Le Lac")]})
    ch = [x for x in client.get("/api/challenges", headers=H(te)).json() if x["id"] == cid2][0]
    assert ch["status"] == "finished" and ch["winner"] == "Dora"
    cid3 = client.post("/api/challenges", headers=H(te), json={"to": "Dora", "kind": "most_reviews", "days": 2}).json()["id"]
    d = client.post(f"/api/challenges/{cid3}/decline", headers=H(ta)).json()
    assert d["status"] == "declined"


def test_comment_without_key_is_graceful(client):
    t = reg(client, "Fred").json()["token"]
    r = client.post("/api/comment", headers=H(t), json={"poem_key": "K", "title": "T", "poet": "P", "excerpt": "vers"})
    assert r.status_code == 200 and r.json()["available"] is False
    assert client.get("/api/comment", params={"poem_key": "K"}, headers=H(t)).json()["available"] is False


def test_comment_cached_with_fake_ai(client, monkeypatch):
    from app import ai as ai_mod
    calls = []

    async def fake(title, poet, coll, exc):
        calls.append(title)
        return {"context": "Ctx.", "figures": ["Anaphore."]}, "fake-model"

    monkeypatch.setattr(ai_mod, "generate_comment", fake)
    t = reg(client, "Gina").json()["token"]
    body = {"poem_key": "K2", "title": "T", "poet": "P", "excerpt": "vers"}
    a = client.post("/api/comment", headers=H(t), json=body).json()
    b = client.post("/api/comment", headers=H(t), json=body).json()
    assert a["available"] and a["cached"] is False and b["cached"] is True and len(calls) == 1
    assert b["figures"] == ["Anaphore."] and b["ai"] is True


def test_parse_model_json():
    from app.ai import parse_model_json
    assert parse_model_json('```json\n{"contexte":"A.","figures":["x","y","z"]}\n```') == {"context": "A.", "figures": ["x", "y"]}
    assert parse_model_json("nope") is None


def test_full(client):
    # 10 utilisateurs maximum
    n = 0
    while True:
        r = reg(client, f"User{n}")
        if r.status_code == 403:
            assert "complet" in r.json()["detail"]
            break
        n += 1
        assert n < 20
