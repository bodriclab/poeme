import os
import tempfile

import pytest
from fastapi.testclient import TestClient

os.environ["POEME_DB"] = os.path.join(tempfile.mkdtemp(), "admin.db")
os.environ["INVITE_CODE"] = "SECRET1"
os.environ.pop("GEMINI_API_KEY", None)
os.environ.pop("ADMIN_PSEUDO", None)

from app import db  # noqa: E402


@pytest.fixture()
def client(monkeypatch):
    # base neuve pour chaque test
    path = os.path.join(tempfile.mkdtemp(), "a.db")
    monkeypatch.setattr(db, "DB_PATH", path)
    from app.main import app
    with TestClient(app) as c:
        yield c


def reg(client, pseudo):
    r = client.post("/api/register", json={"pseudo": pseudo, "invite_code": "SECRET1"})
    assert r.status_code == 200, r.text
    return r.json()["token"]


def H(tok):
    return {"Authorization": f"Bearer {tok}"}


def ev(i, type_="learned", poem="P1"):
    return {"client_id": f"c{i}", "type": type_, "poem_key": poem, "poem_title": poem, "poet": "X",
            "rating": None, "day": "2026-12-20"}


def test_is_admin_in_me(client):
    tc = reg(client, "cédric")  # insensible à la casse
    ta = reg(client, "Alice")
    assert client.get("/api/me", headers=H(tc)).json()["is_admin"] is True
    me = client.get("/api/me", headers=H(ta)).json()
    assert me["is_admin"] is False
    assert me["pseudo"] == "Alice" and "score" in me  # anciens champs inchangés


def test_admin_pseudo_configurable(client, monkeypatch):
    monkeypatch.setenv("ADMIN_PSEUDO", "Boss")
    tb = reg(client, "BOSS")
    tc = reg(client, "Cédric")
    assert client.get("/api/me", headers=H(tb)).json()["is_admin"] is True
    assert client.get("/api/me", headers=H(tc)).json()["is_admin"] is False
    assert client.get("/api/admin/users", headers=H(tc)).status_code == 403


def test_admin_rights(client):
    tc = reg(client, "Cédric")
    ta = reg(client, "Alice")
    assert client.get("/api/admin/users").status_code == 401
    assert client.get("/api/admin/users", headers=H(ta)).status_code == 403
    assert client.delete("/api/admin/users/Cédric", headers=H(ta)).status_code == 403
    assert client.get("/api/admin/users", headers=H(tc)).status_code == 200


def test_admin_list(client):
    tc = reg(client, "Cédric")
    ta = reg(client, "Alice")
    reg(client, "Bob")
    client.post("/api/sync", headers=H(ta), json={"stats": {"poems_count": 3, "score": 42.4},
                                                  "events": [ev(1), ev(2, "review")]})
    rows = client.get("/api/admin/users", headers=H(tc)).json()
    by = {r["pseudo"]: r for r in rows}
    assert set(by) == {"Cédric", "Alice", "Bob"}
    a = by["Alice"]
    assert a["poems_count"] == 3 and a["score"] == 42.4 and a["gems"] == 42 and a["events_count"] == 2
    assert a["created_at"] and a["last_activity"] and a["is_admin"] is False
    assert by["Cédric"]["is_admin"] is True
    assert by["Bob"]["last_activity"] is None
    assert "token" not in a


def test_delete_cascade(client):
    tc = reg(client, "Cédric")
    ta = reg(client, "Alice")
    tb = reg(client, "Bob")
    client.post("/api/sync", headers=H(ta), json={"events": [ev(1), ev(2)]})
    client.post("/api/sync", headers=H(tb), json={"events": [ev(3)]})
    # défis dans les deux sens
    assert client.post("/api/challenges", headers=H(ta), json={"to": "Bob", "kind": "most_reviews", "days": 3}).status_code == 200
    assert client.post("/api/challenges", headers=H(tb), json={"to": "Alice", "kind": "most_reviews", "days": 3}).status_code == 200
    assert client.post("/api/challenges", headers=H(tc), json={"to": "Bob", "kind": "most_reviews", "days": 3}).status_code == 200

    r = client.delete("/api/admin/users/alice", headers=H(tc))  # insensible à la casse
    assert r.status_code == 200, r.text
    assert r.json()["deleted"] == "Alice" and r.json()["events_deleted"] == 2 and r.json()["challenges_deleted"] == 2

    # le jeton de l'ancien compte ne marche plus
    assert client.get("/api/me", headers=H(ta)).status_code == 401
    # plus rien ne référence le compte supprimé
    with db.connect() as c:
        assert c.execute("SELECT COUNT(*) n FROM users WHERE pseudo='Alice'").fetchone()["n"] == 0
        ids = {r["id"] for r in c.execute("SELECT id FROM users")}
        for e in c.execute("SELECT user_id FROM events"):
            assert e["user_id"] in ids
        for ch in c.execute("SELECT from_user, to_user FROM challenges"):
            assert ch["from_user"] in ids and ch["to_user"] in ids
        assert c.execute("PRAGMA foreign_key_check").fetchall() == []
    # les autres comptes fonctionnent toujours
    assert client.get("/api/challenges", headers=H(tb)).status_code == 200
    assert len(client.get("/api/challenges", headers=H(tb)).json()) == 1
    lb = client.get("/api/leaderboard", headers=H(tb)).json()
    assert "Alice" not in [x["pseudo"] for x in lb]
    assert client.get("/api/feed", headers=H(tb)).status_code == 200
    # le pseudo redevient libre
    reg(client, "Alice")
    assert client.delete("/api/admin/users/Inconnu", headers=H(tc)).status_code == 404


def test_admin_cannot_delete_self(client):
    tc = reg(client, "Cédric")
    for name in ("Cédric", "cédric", "CÉDRIC"):
        r = client.delete("/api/admin/users/" + name, headers=H(tc))
        assert r.status_code == 400, (name, r.text)
    assert client.get("/api/me", headers=H(tc)).status_code == 200
