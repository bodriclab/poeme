"""SQLite access (stdlib only). One connection per call; fine for < 10 users."""
import os
import sqlite3
from contextlib import contextmanager

DB_PATH = os.environ.get("POEME_DB", "data/poeme.db")

SCHEMA = """
CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  pseudo TEXT NOT NULL UNIQUE COLLATE NOCASE,
  token TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  poems_count INTEGER NOT NULL DEFAULT 0,
  known_count INTEGER NOT NULL DEFAULT 0,
  verses INTEGER NOT NULL DEFAULT 0,
  words INTEGER NOT NULL DEFAULT 0,
  score REAL NOT NULL DEFAULT 0,
  stats_updated_at TEXT
);
CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id),
  client_id TEXT NOT NULL,
  type TEXT NOT NULL,            -- learned | known | review
  poem_key TEXT NOT NULL,        -- Wikisource page title
  poem_title TEXT NOT NULL,
  poet TEXT NOT NULL DEFAULT '',
  rating TEXT,                   -- for reviews: rate | difficile | bien | parfait
  day TEXT NOT NULL,             -- local day YYYY-MM-DD of the user
  created_at TEXT NOT NULL,
  UNIQUE(user_id, client_id)
);
CREATE INDEX IF NOT EXISTS idx_events_user_day ON events(user_id, day);
CREATE INDEX IF NOT EXISTS idx_events_created ON events(created_at);
CREATE TABLE IF NOT EXISTS challenges (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  from_user INTEGER NOT NULL REFERENCES users(id),
  to_user INTEGER NOT NULL REFERENCES users(id),
  kind TEXT NOT NULL,            -- learn_poem | most_reviews
  poem_key TEXT,
  poem_title TEXT,
  poet TEXT,
  days INTEGER NOT NULL,
  status TEXT NOT NULL,          -- pending | active | declined
  created_at TEXT NOT NULL,
  start_day TEXT,                -- set when accepted
  end_day TEXT
);
CREATE TABLE IF NOT EXISTS user_poems (
  user_id INTEGER NOT NULL REFERENCES users(id),
  poem_key TEXT NOT NULL,        -- titre de la page Wikisource
  title TEXT NOT NULL,
  poet TEXT NOT NULL DEFAULT '',
  collection TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL,          -- queued (à apprendre) | learned (appris) | known (déjà connu)
  updated_at TEXT NOT NULL,
  PRIMARY KEY(user_id, poem_key)
);
CREATE TABLE IF NOT EXISTS poem_shares (
  user_id INTEGER PRIMARY KEY REFERENCES users(id),
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS poem_suggestions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  from_user INTEGER NOT NULL REFERENCES users(id),
  to_user INTEGER NOT NULL REFERENCES users(id),
  poem_key TEXT NOT NULL,
  poem_title TEXT NOT NULL,
  poet TEXT NOT NULL DEFAULT '',
  collection TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL,          -- pending | accepted | declined
  created_at TEXT NOT NULL,
  answered_at TEXT
);
CREATE TABLE IF NOT EXISTS comments (
  poem_key TEXT PRIMARY KEY,
  context TEXT NOT NULL,
  figures TEXT NOT NULL,         -- JSON list of strings
  model TEXT NOT NULL,
  created_at TEXT NOT NULL
);
"""


def init_db() -> None:
    d = os.path.dirname(DB_PATH)
    if d:
        os.makedirs(d, exist_ok=True)
    with connect() as c:
        c.executescript(SCHEMA)


@contextmanager
def connect():
    conn = sqlite3.connect(DB_PATH, timeout=10)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys=ON")
    conn.execute("PRAGMA journal_mode=WAL")
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
