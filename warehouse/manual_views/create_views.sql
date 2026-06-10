-- manual_views/create_views.sql
--
-- These objects are maintained by hand, not by dbt. Run this against the
-- warehouse when the ship registry changes:
--
--     duckdb ../data/kraken_warehouse.duckdb < manual_views/create_views.sql
--
-- NOTE: the ship_ids below are hand-keyed against the catalogue.

CREATE SCHEMA IF NOT EXISTS manual;

CREATE OR REPLACE VIEW manual.ship_overrides AS
SELECT * FROM (VALUES
    (4,  TRUE,  -10),   -- ghost ship, banned from sanctioned raids
    (8,  FALSE, -5),    -- nerfed
    (21, FALSE, -3),    -- slight nerf
    (13, TRUE,  0)      -- banned
) AS t(ship_id, is_banned, power_adjustment);
