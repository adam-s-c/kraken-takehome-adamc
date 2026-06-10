# Data Dictionary & Tribal Knowledge

This describes the Kraken Trading Co. warehouse **as it exists today**, not as
it should be. Some of what follows is the kind of thing you'd pick up from the
team in your first week — including a few things that turn out not to be quite
true. Treat it the way you'd treat any hand-off: useful, but verify before you
trust.

The warehouse is a single DuckDB file: `data/kraken_warehouse.duckdb`.

---

## Source / bronze (`raw` schema)

Ingestion from the fleet's logbook systems, plus the static ship registry.
One row per source record, minimal cleaning.

| Table | Grain | Notes |
|---|---|---|
| `raw.captains` | one row per captain | Contains PII (`parley_address`). Logbook timestamps are **UTC**. |
| `raw.raids` | one row per raid | `status` ∈ {`plundered`, `abandoned`, `repelled`}. `is_sanctioned` bool (under letter of marque). `started_at_utc` is **UTC**. |
| `raw.plunder_sales` | one row per sale | Revenue from fencing plunder. `status` ∈ {`settled`, `disputed`}. Amounts in `bits` (8 bits = 1 piece of eight). |
| `raw.captain_ships` | one row per (captain, ship) | The fleet a captain commands. |
| `raw.ships` | one row per ship (150) | Static registry. `length_m`, `burden_tons`. |
| `raw.ship_stats` | one row per (ship, stat) | Long format. |
| `raw.ship_class_map` | one row per (ship, class) | `slot` 1 = primary rig, 2 = secondary. |
| `raw.ship_classes` | one row per class (18) | Static reference. |

> The fleet sails out of **Port Royal**. Logbooks are kept in UTC; the war
> council thinks and reports in Port Royal time (`America/Jamaica`, UTC-5).
> May 2026 is UTC-5.

---

## The dbt project (`warehouse/`)

```
staging/        stg_* — "cleaned" source models
intermediate/   the enriched layer the marts build on ("the semi-gold")
gold/           the official mart layer
analytics/      the growth team's mart layer
reporting/      the layer the exec dashboards read from
experiments/    where new models get prototyped
snapshots/      SCD2 history
```

### staging (`staging` schema)
`stg_captains`, `stg_raids`, `stg_plunder_sales`, `stg_ships`. Light cleaning,
mostly. `stg_raids` does rather more than that.

### intermediate (`intermediate` schema)
`int_raids_enriched` — raids enriched with the ship used and its class. Most of
the marts depend on this. It's the model people are most nervous about touching.

### gold (`gold` schema) — "the official marts"
| Model | Notes |
|---|---|
| `dim_captain` | One row per captain. PII lives here. |
| `dim_ship` | Ship attributes + the fleet master's banned/nerfed overrides. |
| `fct_raids` | Per-raid fact. **Treated as the source of truth for raid counts.** |
| `fct_plunder_sales` | Per-sale revenue fact. |
| `fct_plunder_sales_old` | Older revenue model. Kept "for prize-money reconciliation." |

### analytics (`analytics` schema) — the growth team's marts
| Model | Notes |
|---|---|
| `raids_fact` | Raid activity per captain per day. Growth team built this for their funnels. |
| `captain_360` | "Single view of the captain." Has plunders, profile, contact info. |

### reporting (`reporting` schema) — what the dashboards read
| Model | Notes |
|---|---|
| `daily_active_captains` | Powers the exec "Daily Raids" board tile. |
| `captain_health_dashboard` | Powers the retention dashboard. Desertion risk per captain. |

### experiments (`experiments` schema)
| Model | Notes |
|---|---|
| `churn_score_v3` | Desertion-probability model. Marked experimental. |
| `matchmaking_test_v7` | A raid fair-pairing spike. |

### snapshots (`snapshots` schema)
`class_snapshot` — SCD2 history of the ship-class reference table.

---

## Objects that are NOT in dbt

These exist in the database but dbt doesn't build them:

- `manual.ship_overrides` — a view the fleet master maintains by hand. The SQL
  is in `warehouse/manual_views/create_views.sql` and gets run manually when it
  changes. (`dbt` has a `source` pointing at it.)
- `legacy.captain_rankings` — a table a cron'd Python script writes. A Metabase
  dashboard still reads it. Nobody on the current team wrote it.

---

## Tribal knowledge (what the team will tell you)

These are things you'd hear in your first week. Some are load-bearing facts;
some are folklore. Part of the job is telling them apart.

- *"`gold.fct_raids` is the source of truth for raids."* It's certainly the one
  with the best name.
- *"The board's Daily Raids tile comes off `reporting.daily_active_captains`."*
- *"Just run `dbt run`, not `dbt build` — the build's been red for ages, it's a
  test thing, not a real problem."*
- *"Don't touch `int_raids_enriched`, everything depends on it."*
- *"`churn_score_v3` is just an experiment."* — Anne built it before she left.
- *"`captain_360` and `dim_captain` are basically the same thing, use whichever."*
- *"Raid timestamps are in the database, just cast them to a date."*
- *"`fct_plunder_sales_old`? Leave it, finance needs it." — though nobody's checked.*

## What's NOT in this dataset

No raid-by-raid telemetry beyond what's in `raw.raids`, no recruitment spend, no
app analytics events. If your design would benefit from data that doesn't exist,
note it — don't invent it.
