-- Comments left on the coming-soon page. The email is optional; nothing else
-- about the visitor is stored.
CREATE TABLE feedback (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  message TEXT NOT NULL,
  email TEXT
);
