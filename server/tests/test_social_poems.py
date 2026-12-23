import os
import tempfile

import pytest
from fastapi.testclient import TestClient

os.environ["INVITE_CODE"] = "SECRET1"
os.environ.pop("GEMINI_API_KEY", None)

from app import db  # noqa: E402


@pytest.fixture()
def client(monkeypatch):
    monkeypatch.setattr(db, "DB_PATH", os.path.join(tempfile.mkdtemp(), "s.db"))
    from app.main import app
    with TestClient(app) as c:
        yield c


def reg(client, pseudo):
    r = client.post("/api/register", json={"pseudo": pseudo, "invite_code": "SECRET1"})
    assert r.status_code == 200, r.text
    return r.json()["token"]


def H(tok):
    return {"Authorization": f"Bearer {tok}"}


def ev(i, type_, poem):
    return {"client_id": f"c{i}", "type": type_, "poem_key": poem, "poem_title": poem, "poet": "X",
            "rating": None, "day": "2026-12-20"}


def poem(key, status, poet="Victor Hugo"):
    return {"poem_key": key, "title": key, "poet": poet, "collection": "Recueil", "status": status}


def test_old_app_sync_still_works_and_friend_poems_fallback(client):
    ta = reg(client, "Alice")
    tb = reg(client, "Bob")
    # ancienne appli : pas de champ "poems"
    r = client.post("/api/sync", headers=H(ta), json={"stats": {"poems_count": 1}, "events": [ev(1, "learned", "Le Lac"), ev(2, "known", "Le Cor")]})
    assert r.status_code == 200 and r.json()["accepted"] == 2
    d = client.get("/api/friends/Alice", headers=H(tb)).json()
    assert d["poems_shared"] is False
    assert {(p["poem_key"], p["status"]) for p in d["poems"]} == {("Le Lac", "learned"), ("Le Cor", "known")}
    fp = client.get("/api/poems/friends", headers=H(tb)).json()
    assert {(x["pseudo"], x["poem_key"], x["status"]) for x in fp} == {("Alice", "Le Lac", "learned"), ("Alice", "Le Cor", "known")}


def test_shared_poems_with_status(client):
    ta = reg(client, "Alice")
    tb = reg(client, "Bob")
    r = client.post("/api/sync", headers=H(ta), json={"events": [ev(1, "learned", "Le Lac")], "poems": [
        poem("Le Lac", "learned"), poem("Les Djinns", "queued"), poem("Le Cor", "known")]})
    assert r.status_code == 200
    d = client.get("/api/friends/Alice", headers=H(tb)).json()
    assert d["poems_shared"] is True and d["poems_updated_at"]
    assert [(p["poem_title"], p["status"]) for p in d["poems"]] == [("Les Djinns", "queued"), ("Le Lac", "learned"), ("Le Cor", "known")]
    # remplacement complet : un poème retiré disparaît
    client.post("/api/sync", headers=H(ta), json={"poems": [poem("Le Lac", "learned")]})
    d = client.get("/api/friends/Alice", headers=H(tb)).json()
    assert [p["poem_key"] for p in d["poems"]] == ["Le Lac"]
    # liste vide partagée = liste vide (et non « non partagée »)
    client.post("/api/sync", headers=H(ta), json={"poems": []})
    d = client.get("/api/friends/Alice", headers=H(tb)).json()
    assert d["poems_shared"] is True and d["poems"] == []
    assert client.post("/api/sync", headers=H(ta), json={"poems": [poem("X", "bogus")]}).status_code == 422


def test_friends_poems_excludes_me(client):
    ta = reg(client, "Alice")
    tb = reg(client, "Bob")
    client.post("/api/sync", headers=H(ta), json={"poems": [poem("Les Djinns", "queued")]})
    client.post("/api/sync", headers=H(tb), json={"poems": [poem("Le Lac", "learned")]})
    fp = client.get("/api/poems/friends", headers=H(tb)).json()
    assert [(x["pseudo"], x["poem_key"], x["status"]) for x in fp] == [("Alice", "Les Djinns", "queued")]
    assert client.get("/api/poems/friends").status_code == 401


def test_poem_suggestions_flow(client):
    ta = reg(client, "Alice")
    tb = reg(client, "Bob")
    tc = reg(client, "Carl")
    body = {"to": "Bob", "poem_key": "Le Lac", "poem_title": "Le Lac", "poet": "Lamartine"}
    assert client.post("/api/poem-suggestions", headers=H(ta), json={**body, "to": "Alice"}).status_code == 422
    assert client.post("/api/poem-suggestions", headers=H(ta), json={**body, "to": "Nobody"}).status_code == 404
    r = client.post("/api/poem-suggestions", headers=H(ta), json=body)
    assert r.status_code == 200 and r.json()["status"] == "pending" and r.json()["from"] == "Alice" and r.json()["duplicate"] is False
    sid = r.json()["id"]
    assert client.post("/api/poem-suggestions", headers=H(ta), json=body).json()["duplicate"] is True

    rb = client.get("/api/poem-suggestions", headers=H(tb)).json()
    assert [x["id"] for x in rb["received"]] == [sid] and rb["sent"] == []
    ra = client.get("/api/poem-suggestions", headers=H(ta)).json()
    assert [x["id"] for x in ra["sent"]] == [sid] and ra["received"] == []
    assert client.get("/api/poem-suggestions", headers=H(tc)).json() == {"received": [], "sent": []}

    assert client.post(f"/api/poem-suggestions/{sid}/accept", headers=H(ta)).status_code == 403
    assert client.post(f"/api/poem-suggestions/{sid}/accept", headers=H(tc)).status_code == 404
    acc = client.post(f"/api/poem-suggestions/{sid}/accept", headers=H(tb))
    assert acc.status_code == 200 and acc.json()["status"] == "accepted" and acc.json()["answered_at"]
    assert client.post(f"/api/poem-suggestions/{sid}/decline", headers=H(tb)).status_code == 409
    # le fil d'activité historique reste inchangé (compatibilité anciennes applis)
    assert client.get("/api/feed", headers=H(tb)).json() == []

    sid2 = client.post("/api/poem-suggestions", headers=H(ta), json={**body, "poem_key": "Le Cor", "poem_title": "Le Cor"}).json()["id"]
    assert client.post(f"/api/poem-suggestions/{sid2}/decline", headers=H(tb)).json()["status"] == "declined"


def test_admin_delete_removes_new_tables(client):
    tc = reg(client, "Cédric")
    ta = reg(client, "Alice")
    tb = reg(client, "Bob")
    client.post("/api/sync", headers=H(ta), json={"poems": [poem("Le Lac", "learned")]})
    client.post("/api/poem-suggestions", headers=H(ta), json={"to": "Bob", "poem_key": "K", "poem_title": "K"})
    client.post("/api/poem-suggestions", headers=H(tb), json={"to": "Alice", "poem_key": "K2", "poem_title": "K2"})
    assert client.delete("/api/admin/users/Alice", headers=H(tc)).status_code == 200
    with db.connect() as c:
        assert c.execute("SELECT COUNT(*) n FROM user_poems").fetchone()["n"] == 0
        assert c.execute("SELECT COUNT(*) n FROM poem_shares").fetchone()["n"] == 0
        assert c.execute("SELECT COUNT(*) n FROM poem_suggestions").fetchone()["n"] == 0
        assert c.execute("PRAGMA foreign_key_check").fetchall() == []
    assert client.get("/api/poem-suggestions", headers=H(tb)).json() == {"received": [], "sent": []}
