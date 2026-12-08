SET NAMES utf8mb4;
DROP DATABASE IF EXISTS ozo_it_main;
DROP DATABASE IF EXISTS info;
DROP DATABASE IF EXISTS `ozo-it-hyphen`;
DROP DATABASE IF EXISTS `x-ozo-it-hyphen`;
DROP DATABASE IF EXISTS ozo_it_broken;

CREATE DATABASE ozo_it_main CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE ozo_it_main;

CREATE TABLE customer (
    customer_id  INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    name         VARCHAR(100)  NOT NULL,
    balance      DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    created_at   DATETIME(6)   NOT NULL,
    note         TEXT          NULL,
    raw_bytes    VARBINARY(16) NULL,
    PRIMARY KEY (customer_id)
) ENGINE=InnoDB;

CREATE TABLE audit_log (
    audit_id     INT UNSIGNED NOT NULL AUTO_INCREMENT,
    customer_id  INT UNSIGNED NOT NULL,
    action       VARCHAR(20)  NOT NULL,
    PRIMARY KEY (audit_id),
    CONSTRAINT fk_audit_customer FOREIGN KEY (customer_id)
        REFERENCES customer (customer_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE legacy_counter (
    counter_id INT NOT NULL PRIMARY KEY,
    hits       INT NOT NULL
) ENGINE=Aria;

CREATE TABLE big (
    big_id INT UNSIGNED NOT NULL PRIMARY KEY,
    digest CHAR(64)     NOT NULL
) ENGINE=InnoDB;

CREATE TRIGGER customer_ai AFTER INSERT ON customer FOR EACH ROW
    INSERT INTO audit_log (customer_id, action) VALUES (NEW.customer_id, 'insert');

INSERT INTO customer (name, balance, created_at, note, raw_bytes) VALUES
    (CONCAT('Bison ', CHAR(0xF09FA6AC USING utf8mb4)), 12.34, '2026-12-06 04:00:00.123456', NULL, 0x00275C0A0D1AFF),
    ('Zoë', -0.01, '2026-01-01 00:00:00.000001', '', NULL),
    ('日本', 9999999999.99, '2026-06-30 23:59:59.999999', 'line1\nline2\ttab', X''),
    (CONCAT('ext-B ', CHAR(0xF0A09C8E USING utf8mb4)), 0.00, '2026-02-28 12:00:00', 'O''Brien \\ back', NULL);

INSERT INTO legacy_counter VALUES (1, 10), (2, 20);
INSERT INTO big (big_id, digest) SELECT seq, SHA2(seq, 256) FROM seq_1_to_50000;

CREATE VIEW v_customer_balance AS
    SELECT customer_id, name, balance FROM customer WHERE balance <> 0;

DELIMITER //
CREATE PROCEDURE p_add_customer(IN p_name VARCHAR(100))
    MODIFIES SQL DATA
BEGIN
    INSERT INTO customer (name, created_at) VALUES (p_name, NOW(6));
END//
CREATE FUNCTION f_total_balance() RETURNS DECIMAL(14,2)
    READS SQL DATA
BEGIN
    RETURN (SELECT COALESCE(SUM(balance), 0) FROM customer);
END//
DELIMITER ;

CREATE EVENT e_nightly_noop ON SCHEDULE EVERY 1 DAY DISABLE
    DO DELETE FROM audit_log WHERE 1 = 0;

-- Substring trap for the skip list (MARIADB_DUMP_SKIP_DB has information_schema)
CREATE DATABASE info CHARACTER SET utf8mb4;
CREATE TABLE info.thing (thing_id INT PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO info.thing VALUES (1);

-- Retention-pattern trap: the pattern "*-ozo-it-hyphen-mysqldump*" (today's line 130)
-- also matches "20261201-040000-x-ozo-it-hyphen-mysqldump.sql.bz2"
CREATE DATABASE `ozo-it-hyphen` CHARACTER SET utf8mb4;
CREATE TABLE `ozo-it-hyphen`.t (t_id INT PRIMARY KEY) ENGINE=InnoDB;
CREATE DATABASE `x-ozo-it-hyphen` CHARACTER SET utf8mb4;
CREATE TABLE `x-ozo-it-hyphen`.t (t_id INT PRIMARY KEY) ENGINE=InnoDB;

-- Deterministic mid-dump failure: a valid table, then an invalid view
CREATE DATABASE ozo_it_broken;
CREATE TABLE ozo_it_broken.a_ok (a_id INT PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO ozo_it_broken.a_ok VALUES (1);
CREATE TABLE ozo_it_broken.gone (gone_id INT) ENGINE=InnoDB;
CREATE VIEW ozo_it_broken.z_bad AS SELECT gone_id FROM ozo_it_broken.gone;
DROP TABLE ozo_it_broken.gone;
