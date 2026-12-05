import Foundation

let targetSchemaVersion = schemaVersion

let schemaSQL = """
CREATE TABLE IF NOT EXISTS exercises (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    name              TEXT NOT NULL UNIQUE,
    category          TEXT NOT NULL DEFAULT '其他',
    bw_ratio          REAL NOT NULL DEFAULT 0,
    increment_kg      REAL NOT NULL DEFAULT 2.5,
    primary_muscle    TEXT NOT NULL DEFAULT '',
    secondary_muscle  TEXT
);
CREATE TABLE IF NOT EXISTS records (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    train_date  TEXT NOT NULL,
    exercise_id INTEGER NOT NULL REFERENCES exercises(id),
    note        TEXT NOT NULL DEFAULT '',
    created_at  TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
);
CREATE TABLE IF NOT EXISTS sets (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    record_id INTEGER NOT NULL REFERENCES records(id) ON DELETE CASCADE,
    set_no    INTEGER NOT NULL,
    reps      INTEGER NOT NULL,
    weight    REAL NOT NULL,
    is_warmup INTEGER NOT NULL DEFAULT 0,
    rir       INTEGER
);
CREATE TABLE IF NOT EXISTS body_weights (
    measure_date TEXT PRIMARY KEY,
    weight       REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS settings (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS plans (
    id   INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS plan_items (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    plan_id     INTEGER NOT NULL REFERENCES plans(id) ON DELETE CASCADE,
    weekday     INTEGER NOT NULL CHECK (weekday BETWEEN 0 AND 6),
    position    INTEGER NOT NULL,
    exercise_id INTEGER NOT NULL REFERENCES exercises(id),
    sets        INTEGER NOT NULL,
    reps        INTEGER NOT NULL,
    weight      REAL,
    reps_min    INTEGER NOT NULL DEFAULT 0,
    reps_max    INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_records_date ON records(train_date);
CREATE INDEX IF NOT EXISTS idx_plan_items_plan ON plan_items(plan_id, weekday, position);
CREATE INDEX IF NOT EXISTS idx_records_exercise ON records(exercise_id);
CREATE INDEX IF NOT EXISTS idx_sets_record ON sets(record_id);
"""
