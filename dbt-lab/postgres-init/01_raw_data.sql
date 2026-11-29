-- Runs once on first container start (empty data volume).
-- Source tables for basic user management.

CREATE SCHEMA IF NOT EXISTS raw;

CREATE TABLE raw.users (
    id          SERIAL PRIMARY KEY,
    user_name   VARCHAR(100) NOT NULL,
    email       VARCHAR(255) NOT NULL UNIQUE,
    created_at  TIMESTAMP NOT NULL DEFAULT now(),
    updated_at  TIMESTAMP NOT NULL DEFAULT now()
);

INSERT INTO raw.users (user_name, email, created_at, updated_at) VALUES
    ('alice smith',   'alice@example.com',  '2026-11-01 09:00', '2026-11-01 09:00'),
    ('bob johnson',   'bob@example.com',    '2026-11-02 10:30', '2026-11-02 10:30'),
    ('carol williams','carol@example.com',  '2026-11-03 11:15', '2026-11-03 11:15'),
    ('dave brown',    'dave@example.com',   '2026-11-04 14:45', '2026-11-04 14:45'),
    ('eve davis',     'eve@example.com',    '2026-11-05 16:20', '2026-11-05 16:20');

-- Event table used by the microbatch example (one row per user action).
CREATE TABLE raw.user_events (
    event_id    SERIAL PRIMARY KEY,
    user_id     INT NOT NULL REFERENCES raw.users(id),
    event_type  VARCHAR(50) NOT NULL,
    event_time  TIMESTAMP NOT NULL
);

-- 9 days of events (2026-11-20 .. 2026-11-28), 3 per day, spread across users.
INSERT INTO raw.user_events (user_id, event_type, event_time)
SELECT
    ((d * 3 + n) % 5) + 1,
    (ARRAY['login', 'view_profile', 'logout'])[n + 1],
    (DATE '2026-11-20' + d) + (n * INTERVAL '4 hours') + INTERVAL '8 hours'
FROM generate_series(0, 8) AS d,
     generate_series(0, 2) AS n;
