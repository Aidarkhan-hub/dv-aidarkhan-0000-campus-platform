-- Application schema, created by admin. Mirrors app/db.py (class Item).
CREATE TABLE IF NOT EXISTS campus.items (
    id              INT AUTO_INCREMENT PRIMARY KEY,
    title           VARCHAR(200) NOT NULL,
    description     TEXT         NOT NULL,
    created_at      DATETIME     NOT NULL,
    attachment_key  VARCHAR(300) NULL,
    attachment_name VARCHAR(200) NULL,
    attachment_type VARCHAR(100) NULL
);
