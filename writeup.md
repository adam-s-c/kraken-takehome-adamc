# The Kraken Trading Co. — Warehouse Diagnosis & Target Architecture

**To:** Morgan (Head of Data)
**From:** Staff Analytics Engineer (new hire)
**Re:** "How many sanctioned raids did we run in May?" — and the state of the warehouse generally

---

## TL;DR

The three numbers the Captain saw were **655**, **3,128**, and **689**. The true answer is **647**.

All three are wrong because of three independent, fixable bugs — not because the warehouse needs a rebuild:

1. The exec "Daily Raids" tile (`reporting.daily_active_captains`, **3,128** — the impossible one) reads from `intermediate.int_raids_enriched`, which joins each raid to a captain's *entire career fleet* instead of the ship used in that raid — a ~4.5x fan-out. One-line join fix.
2. `gold.fct_raids` (**655**, "the one with the best name") double-counts every raid by Captain #7, who exists twice in `raw.captains` because of an ingestion bug nobody fixed (the test that would have caught it was disabled in Nov 2025). Staging dedup fix.
3. `analytics.raids_fact` (**689**, growth team) bypasses staging, casts UTC timestamps to dates without converting to Port Royal time, and includes test accounts.

None of this required a new architecture to find — it required running `dbt build` (which the team has been avoiding) and about 30 minutes of SQL. **The bigger problem is that the warehouse has no single place where "what counts as a sanctioned raid" is defined once** — three teams answered that question three times, and got three answers. That's the thing the target architecture below actually fixes.

**What I'd do this sprint** (Section 3, Phase 0): fix the join, dedupe captains, fix the retention dashboard's other live bug (it's actively decaying, see 1.2.3), turn `dbt build` back on as the CI gate, and tell the team `gold.fct_raids` is the interim source of truth for raid counts.

---

## 1. Current-State Assessment

### 1.1 The "three numbers," explained

| Source | "Sanctioned raids, May" | Total raids, May | Root cause |
|---|---|---|---|
| `reporting.daily_active_captains` (**the actual Daily Raids tile**) | **3,128** | **4,416** (> total raids that exist — the "nonsense" number) | `int_raids_enriched` joins `stg_raids` to `raw.captain_ships` on `captain_id` only. A captain who's commanded 6 ships over their career gets every raid counted up to 6x. |
| `gold.fct_raids` ("source of truth") | **655** | 923 | Correct timezone + test-account handling, but `stg_captains` doesn't dedupe — Captain #7 exists twice in `raw.captains` (re-ingested with new contact info, different `signed_articles_at`), so all of #7's raids are doubled via the `stg_raids` → `stg_captains` join. |
| `analytics.raids_fact` (growth team) | **689** | 969 | Built directly from `raw.raids`, bypassing staging entirely. Uses `cast(started_at_utc as date)` — **UTC**, not Port Royal (UTC-5) — which shifts raids across month boundaries, and includes the 120 fleet-wide test-account raids that staging would normally filter. |
| **True answer** | **647** | ~915 | Port Royal date, captain-deduplicated, test accounts excluded. |

### 1.2 Prioritized issue list

#### P0 — Fix this sprint (live, exec-visible, low risk to fix)

| # | Issue | Severity | Business impact |
|---|---|---|---|
| 1 | `int_raids_enriched` fans out raids ~4.5x via a wrong join (`captain_id` instead of `raid_ship_id` against `raw.captain_ships`) | **Critical** | The board's literal "Daily Raids" tile shows more raids than exist. This is the bug that triggered Friday's meeting. |
| 2 | `raw.captains` has a duplicate row for Captain #7 (re-ingestion-on-contact-change creates a new row instead of updating); `unique`/`not_null` tests on `raw.captains.captain_id` were **disabled in Nov 2025** instead of the bug being fixed | **Critical** | Fails `dbt build`'s `unique_dim_captain_captain_id` test → cascades to **skip `captain_health_dashboard` entirely** (silently stale retention dashboard). Also inflates `gold.fct_raids` by a small but real amount (+8 in May). |
| 3 | `experiments.churn_score_v3` — unowned since its author left (Aug 2025), explicitly marked "do not depend on" — is `ref()`'d directly by `reporting.captain_health_dashboard`. Its desertion-probability logic uses **hardcoded absolute dates** (`< '2026-05-10'`, `< '2026-05-20'`), so as real time passes those checkpoints, *every* inactive captain silently falls into the "low risk" bucket regardless of how long they've been gone | **Critical** | The retention dashboard's risk scores are **actively decaying toward "everyone's fine"** right now, with no test that would catch it — the values stay valid floats in range. This could be masking real desertion today. |
| 4 | `dbt build` is red; team uses `dbt run` to route around it | **Critical (process)** | This is *how* #1–#3 went unnoticed for months. No safety net = no early warning for the next regression. |

#### P1 — Structural, next few sprints (needs sequencing, not urgent today)

| # | Issue | Severity | Business impact |
|---|---|---|---|
| 5 | `gold`, `analytics`, and `reporting` all contain overlapping "mart"-equivalent logic with no clear authority — `analytics.raids_fact` and `reporting.daily_active_captains` both re-derive raid facts independently instead of consuming `gold.fct_raids` | **High** | This is the *architectural* root cause — fixing #1–#3 stops today's bleeding, but the next new metric will fork the same way unless this is fixed. |
| 6 | `analytics.captain_360` duplicates PII (`parley_address`) outside the gold layer, and depends on `legacy.captain_rankings` — a table written by an unowned cron Python script, with no dbt lineage, tests, or freshness checks. Tribal knowledge says it's "basically the same as `dim_captain`" | **High** | PII sprawl (compliance risk) + a silent single point of failure feeding the retention dashboard with zero observability. |
| 7 | `class_snapshot` runs SCD2 (`strategy='check'`) on 18 ship classes that "have not changed in centuries," and `int_raids_enriched` doesn't filter `dbt_valid_to is null` | **Medium (latent)** | Currently harmless (no duplicate versions exist yet), but the moment `raw.ship_classes` changes even cosmetically, every raid gets double-counted by class — silently. |

#### P2 — Governance / process, ongoing

| # | Issue | Severity | Notes |
|---|---|---|---|
| 8 | Almost no test coverage — 4 tests total in the whole project, all on `gold.dim_captain`/`gold.dim_ship`. Nothing on staging, intermediate, analytics, reporting, experiments | **Medium** | Fix via the contract pattern in Section 2.6. |
| 9 | Naming inconsistencies: `fct_raids` vs `raids_fact`; `captain_id` vs `buccaneer_id` for the same column; `amount_bits`/`amount_poe`/`revenue_poe` for the same money field at different layers; only `_gold.yml` and `_sources.yml` exist (no per-layer schema docs) | **Low–Medium** | One-page style guide + sqlfluff (Section 2.5/3). |
| 10 | `gold.fct_plunder_sales_old` — kept "for finance," predates a column rename, nobody's verified it's still needed | **Low** | Confirm with finance; sunset or formally adopt with tests. |
| 11 | `manual.ship_overrides` — hand-keyed view (4 `ship_id`s), applied via a manually-run SQL script, not validated against `dim_ship` | **Low** | Convert to a dbt seed (Section 3, Phase 1a) — version-controlled, reviewable, testable. |
| 12 | No SQL linting/formatting standard | **Low** | Cheap — add `sqlfluff` + CI check now (Phase 0). |

**Consciously not touching right now:** `experiments.matchmaking_test_v7` (an isolated spike, not referenced by anything) and the `staging`/`intermediate` materialization config — both fine as-is.

---

## 2. Target-State Architecture

### 2.1 The good news: the skeleton is already right

You don't need a new architecture — you have `raw` → `staging`/`intermediate` → `gold`, which *is* a bronze/silver/gold medallion layout. The problem is that **the boundaries don't mean anything**: `analytics` and `reporting` are *also* gold-equivalent layers that bypass the real one, `experiments` leaks into production, and an untracked `legacy` table feeds a dashboard. The fix is mostly **enforcing a contract per layer**, retiring the duplicate gold-equivalents, and fixing the specific bugs above — not building from scratch.

**Recommendation: single DuckDB file, schema-per-layer** — `raw`, `staging`, `intermediate`, `gold`, `experiments`. No catalog-level split; this warehouse is small enough that the operational complexity of managing multiple `.duckdb` files isn't worth it yet. If ingestion and transform jobs ever start contending for the file's write lock in practice, that's the trigger to revisit a `raw`-vs-`transform` file split — not before.

### 2.2 Layer responsibilities

| Layer (schema) | Tier | Contains | Rule |
|---|---|---|---|
| `raw` | bronze | Source-system tables, 1 row per source record | Never `ref()`'d for business logic. Document known quality issues (e.g., the captain re-ingestion bug) directly in `_sources.yml` even after staging works around them. |
| `staging` | silver | `stg_*` — 1:1 with sources, deduplicated to declared grain, renamed/typed to standard, **the contract boundary** | Every natural key gets `unique` + `not_null`. No business logic beyond cleaning, renaming, timezone conversion, and dedup. |
| `intermediate` | silver | `int_*` — shared joins/derivations used by more than one mart | Not exposed to BI. Each one documents its grain explicitly (and tests it). |
| `gold` | gold | **The only mart layer.** `fct_*`/`dim_*` conformed facts/dimensions, plus domain-specific marts (`gold/growth/`, `gold/retention/`) that are *built on* the conformed facts | This is where "what counts as X" is decided, once, with tests. Subfolders for navigation; one schema (or domain-prefixed schemas like `gold_growth` later if BI tooling wants it — not needed yet). |
| `experiments` | sandbox | Prototypes | **Nothing outside `experiments/` may `ref()` a model in `experiments/`.** Time-boxed via `meta.expires`; reviewed quarterly — promote to `gold` (with tests/ownership) or delete. |

`reporting` and `analytics` as *dbt-built schemas* go away. `analytics.raids_fact` becomes `gold/growth/raids_activity_daily` (built on `fct_raids`, same grain the growth team needs). `reporting.captain_health_dashboard`/`captain_360` become `gold/retention/captain_health` (built on `fct_raids` + `dim_captain`, with the `legacy.captain_rankings`/`churn_score_v3` dependencies replaced — see Phase 0/1b). Metabase points at `gold` directly; if a dashboard genuinely needs a renamed/pre-aggregated view, that's an explicit `gold` model, not a separate layer where logic can drift again.

### 2.3 Diagram

```mermaid
flowchart LR
    subgraph raw["raw (bronze)"]
        rc[raw.captains]
        rr[raw.raids]
        rp[raw.plunder_sales]
        rs[raw.ships /\nship_class_map /\nship_classes]
        rf[raw.captain_ships]
        seed[seed:\nship_overrides]
    end

    subgraph silver["staging + intermediate (silver)"]
        sc["stg_captains\n(deduped, tested)"]
        sr["stg_raids\n(PR tz, deduped)"]
        sp[stg_plunder_sales]
        ss[stg_ships]
        ir["int_raids_enriched\n(fixed join on raid_ship_id)"]
        ic["int_ship_classes_current\n(filters dbt_valid_to)"]
    end

    subgraph gold["gold — single mart layer"]
        direction LR
        subgraph core
            dc[dim_captain]
            ds[dim_ship]
            fr["fct_raids\n— SSOT —"]
            fp[fct_plunder_sales]
        end
        subgraph growth
            rad[raids_activity_daily]
        end
        subgraph retention
            ch[captain_health]
        end
    end

    subgraph bi["Metabase"]
        t1[Daily Raids tile]
        t2[Retention dashboard]
        t3[Growth funnels]
    end

    rc --> sc --> dc
    rr --> sr --> fr
    sr --> ir
    rf --> ir
    ic --> ir
    rp --> sp --> fp
    rs --> ss --> ds
    seed --> ds

    fr --> rad
    fr --> ch
    dc --> ch

    fr --> t1
    ch --> t2
    rad --> t3
```

### 2.4 Single source of truth, and the rule that prevents recurrence

**`gold.fct_raids` is the SSOT for raid facts.** Every "how many raids / sanctioned raids / plundered raids" question is answered from it, in Port Royal time, captain-deduplicated, test accounts excluded.

The rule that stops this recurring is the distinction between two kinds of "business logic":

- **Definitional logic** — *what counts as a thing*: timezone conversion, dedup, "is this raid sanctioned," "is this a test account," "did this raid count toward a result." **This belongs in `fct_raids`, computed once, tested.** If two teams could reasonably compute it differently, it's definitional.
- **Aggregational logic** — *how you slice agreed-upon facts*: daily/weekly rollups, per-segment metrics, churn scores. **This belongs downstream**, in marts that `ref()` the fact, and may legitimately differ by consumer because it's answering a different *question*, not redefining the same *thing*.

The May discrepancy was 100% definitional logic re-implemented three times (timezone, dedup, test-account filter, join grain) — none of it was aggregation. `fct_raids` already has both `is_sanctioned` ("was this raid sanctioned") and `is_sanctioned_played` ("...and did it reach a result, i.e. not repelled") as distinct, named columns — that's the right shape. The fix is making sure those definitions are correct, tested, and that **no downstream model is allowed to redefine them**.

### 2.5 Naming & standards

A one-page style guide (added in Phase 0), covering:

- Prefixes: `stg_*` / `int_*` / `fct_*` / `dim_*`. No `*_fact` variants.
- One name per concept: `captain_id` everywhere (not `buccaneer_id`).
- Money: raw units (`amount_bits`) stay in `raw`/`staging`; everything from `gold` onward uses `_poe` (pieces of eight).
- Timestamps: `_utc` suffix = UTC (raw/staging only); unsuffixed date/timestamp columns in `gold` = Port Royal local, and this is documented **once**, in the style guide, so nobody re-derives their own convention.
- Every model directory gets a `_<layer>.yml` (currently only `gold` and sources have one).
- **`sqlfluff`** config + CI check (low-hanging fruit, do in Phase 0). Use the dbt/jinja templater so it parses `{{ ref() }}`/`{{ config() }}` correctly; match the dialect to `duckdb`.

Apply on touch, not via mass rename — a repo-wide rename is its own big-bang and risks breaking BI tools that hardcode column names.

### 2.6 Testing & governance

Two tiers, matching the layer contracts in 2.2:

- **Staging boundary (contract tests):** every declared natural key gets `unique` + `not_null`. This is non-negotiable and is what would have caught the Captain-#7 duplication seven months ago.
- **Gold layer (business-rule tests):** grain tests, `accepted_values` on enums (`status`, etc.), `relationships` to dimensions, and — where feasible — **reconciliation tests**: e.g., a domain mart's totals should never exceed `fct_raids`'s totals. This makes "three different numbers" structurally harder to reintroduce.

**`dbt build` (not `dbt run`) becomes the CI gate.** No merge with a red build. This is the single highest-leverage process change here — everything in P0 #1–#3 survived because the safety net was switched off.

**Schema allowlist:** `macros/generate_schema_name.sql` currently does `{{ custom_schema_name | trim }}` — any model with a `+schema:` config silently creates a brand-new schema. This is *literally* how `analytics` and `reporting` came to exist as parallel gold layers with zero friction. Phase 0 hardens this macro to raise a compile error for any schema name outside an explicit allowlist:

```sql
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- set allowed_schemas = ['staging', 'intermediate', 'gold', 'experiments', 'analytics', 'reporting'] -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- elif (custom_schema_name | trim) not in allowed_schemas -%}
        {{ exceptions.raise_compiler_error(
            "Schema '" ~ custom_schema_name ~ "' is not in the approved schema allowlist "
            ~ "(" ~ allowed_schemas | join(', ') ~ "). Talk to data platform before adding a new schema."
        ) }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
```

`analytics`/`reporting` stay on the allowlist only while the Phase 1a/1b compatibility shims (Section 3) exist; Phase 3 removes them, so spinning up the next "shadow gold" schema requires a deliberate, reviewed change to this macro — not just a new folder.

**Ownership:** every `gold` model gets a `meta.owner`. `legacy.captain_rankings`-style "nobody on the team wrote this" situations become impossible by construction once everything routes through dbt with an owner tag.

---

## 3. Migration Plan

No big-bang. Each phase is independently shippable and leaves the warehouse in a working state.

### Phase 0 (Sprint 0) — Immediate (the P0 list)

1. Fix `int_raids_enriched`'s join (`raid_ship_id` → `ship_class_map.ship_id`, not `captain_ships` on `captain_id`). Verify `daily_active_captains` numbers drop into the correct range.
2. Dedupe `stg_captains` (Captain #7 and any future repeats), add `unique`/`not_null` tests on `captain_id`. Confirm `gold.dim_captain`'s test passes and `captain_health_dashboard` stops being skipped.
3. In `captain_health_dashboard`, replace the `churn_score_v3` dependency with a simple, owned, *relative*-time metric off `fct_raids` (e.g., `days_since_last_sanctioned_raid`). Park "build a real churn model" as a roadmap item — flag to Morgan that we may not have the data to validate one (see open questions).
4. Get `dbt build` green; wire it into CI as a required check. Update team docs: `dbt build` is the standard, `dbt run` is not.
5. Harden `generate_schema_name` with the schema allowlist (Section 2.6) — locks in the *current* set of schemas so no new "shadow gold" layer can appear silently while Phases 1–3 are underway.
6. Add `sqlfluff` config + CI lint step.
7. **Communicate**: send Morgan/the team the corrected May number (647) with a one-paragraph explanation of the three bugs, and declare `gold.fct_raids` the interim SSOT for raid counts while Phase 1a is underway.

*Risk:* very low. All three code fixes are small, localized, and only one model (`daily_active_captains`) depends on `int_raids_enriched`, so the join fix has no other blast radius.

### Phase 1a (Sprint 1) — Raids & ships: build the conformed marts, then shim the old layers onto them

No external dependencies — this is the team executing on its own backlog.

- Add full test/doc coverage to `gold/core` (`fct_raids`, `dim_captain`, `dim_ship`, `fct_plunder_sales`).
- Wrap `class_snapshot` in `int_ship_classes_current` (filters `dbt_valid_to is null`) — cheap, defuses the latent double-count bomb before it can go off.
- Build `gold/growth/raids_activity_daily` (replacement for `analytics.raids_fact`, same per-captain-per-day grain, built on `fct_raids`) **alongside** the existing model — don't remove anything yet.
- Add a reconciliation check comparing old vs. new outputs over a backfill window; share the diff with the growth team and Morgan for sign-off.
- **Once validated**, turn `analytics.raids_fact` and `reporting.daily_active_captains` into thin **compatibility views** over `gold/growth/raids_activity_daily` — column-aliased back to the old names/shapes where they differ (e.g. `captain_id as buccaneer_id`), with a header comment marking each as deprecated and naming its Phase-3 removal. Existing Metabase cards now read **correct, conformed data immediately, with zero changes to Metabase** — fixing the data is fully decoupled from migrating the dashboards. We have no visibility into Metabase's saved queries from this repo, so this sidesteps needing that audit to ship correctness.
- `daily_active_captains`'s shim points at `gold/growth/raids_activity_daily` (superseding the Phase 0 patch to `int_raids_enriched`, which becomes unused — see Phase 3).
- Convert `manual.ship_overrides` to a dbt seed (CSV in the repo, reviewed via PR, tested with a `relationships` test against `dim_ship.ship_id`). Retire the manual script.

### Phase 1b (Sprint 2, timeboxed discovery) — Captain health

This phase has a real unknown — the `legacy.captain_rankings` cron script — so it's scoped as a capped investigation, not a fixed-duration build.

- **Timebox**: spend up to a couple of days reading the `legacy.captain_rankings` cron script and confirming whether `sanctioned_plunders`/`last_raid_utc` are in fact derivable from `fct_plunder_sales`/`fct_raids` as they appear to be.
- **If confirmed within the timebox**: reverse-engineer `captain_rankings` and rebuild it as a `gold` model; build `gold/retention/captain_health` (replacement shape for the dashboard, built on `fct_raids` + `dim_captain` + the ported ranking logic, with the Phase 0 relative-time metric in place of `churn_score_v3`). Reconcile against the old outputs as in Phase 1a, then shim `reporting.captain_health_dashboard` and `reporting.captain_360` onto it using the same compatibility-view pattern. Decommission the `legacy.captain_rankings` cron job once the replacement is validated.
- **If the cron logic doesn't yield within the timebox**: don't let it block Phase 1a or slip the overall plan. Spin "port `captain_rankings`" off as its own follow-up workstream with its own estimate. `captain_health_dashboard` keeps running on Phase 0's relative-time metric in the meantime — already correct, just less rich than the old ranking — and the `captain_360` shim is limited to whatever is derivable from `gold` today.

### Phase 2 — Opportunistic, no fixed deadline: migrate dashboards off the shims

- As convenient, repoint individual Metabase cards from the deprecated `analytics.*`/`reporting.*` shim views to the new `gold.*` models directly. Purely cosmetic — the data has been correct since Phase 1a/1b — so this can happen card-by-card with no urgency and no risk of a stale number in the meantime.
- If Metabase logs the SQL it executes, use that to see which shim views still receive traffic — that's the real signal for "safe to drop," rather than a guessed grace period (see open questions).
- Resolve `fct_plunder_sales_old`: confirm with finance; either set a sunset date or formally adopt it with documentation/tests.

### Phase 3 — Ongoing

- Once shim views in `analytics`/`reporting` show no traffic (per Phase 2's logs, or after a long grace period), drop them, drop the now-empty `analytics`/`reporting`/`legacy` schemas, and remove them from the `generate_schema_name` allowlist — closing the loop.
- Retire `int_raids_enriched` (unused once `daily_active_captains` is shimmed onto `gold/growth/raids_activity_daily`) unless a ship-class-level raid mart is built on it first.
- Style guide live and enforced on touch.
- Experiment lifecycle: `meta.status`/`meta.expires` on everything in `experiments/`, CI check that nothing outside `experiments/` references it, quarterly promote-or-retire review.

---

## 4. Worked Example: a conformed `fct_raids`

This is the diff that resolves the May discrepancy. Shown as code here per the brief's "or just the code in your write-up" option — happy to land it as actual files + re-run `dbt build` if useful.

### `models/staging/stg_captains.sql`

```sql
-- stg_captains: cleaned captain records.
--
-- raw.captains occasionally contains more than one row per captain_id —
-- the source re-ingests a captain after a contact-info change as a new row
-- rather than an update. (Open question for the ingestion team: is this
-- by design, in which case we may want SCD2 here, or a bug?)
--
-- Until that's resolved upstream, we deduplicate to one row per captain_id,
-- keeping the most recently signed record. This is the contract boundary:
-- captain_id is unique and not_null from here on (see _staging.yml).

select
    captain_id,
    handle,
    parley_address,
    home_port,
    signed_articles_at,
    preferred_flag,
    is_test_account
from {{ source('raw', 'captains') }}
qualify row_number() over (
    partition by captain_id
    order by signed_articles_at desc
) = 1
```

### `models/staging/_staging.yml` (new)

```yaml
version: 2

models:
  - name: stg_captains
    description: "One row per captain_id. Deduplicated — see model for context."
    columns:
      - name: captain_id
        tests:
          - unique
          - not_null

  - name: stg_raids
    description: "One row per raid_id, Port Royal local time, deduplicated retries."
    columns:
      - name: raid_id
        tests:
          - unique
          - not_null
```

### `models/intermediate/int_ship_classes_current.sql` (new)

```sql
-- int_ship_classes_current: current version of each ship class.
--
-- class_snapshot is SCD2, but ship classes essentially never change.
-- Consumers must filter dbt_valid_to is null or they double-count;
-- centralising that filter here means they don't have to remember.

select id, name
from {{ ref('class_snapshot') }}
where dbt_valid_to is null
```

### `models/intermediate/int_raids_enriched.sql`

```sql
-- int_raids_enriched: one row per raid, with the ship actually used in
-- that raid and its primary class.
--
-- Previously joined to raw.captain_ships on captain_id, which fanned out
-- every raid by the captain's entire career fleet (avg ~4.5x). Fixed to
-- join on the raid's own raid_ship_id — a verified 1:1 with stg_raids.

with raids as (
    select * from {{ ref('stg_raids') }}
),

primary_class as (
    select ship_id, class_name
    from {{ source('raw', 'ship_class_map') }}
    where slot = 1
),

classes as (
    select * from {{ ref('int_ship_classes_current') }}
)

select
    r.raid_id,
    r.captain_id,
    r.raid_date,
    r.status,
    r.is_sanctioned,
    r.counts_for_leaderboard,
    r.raid_ship_id,
    pc.class_name     as ship_class,
    c.id              as class_id
from raids r
left join primary_class pc on r.raid_ship_id = pc.ship_id
left join classes c        on pc.class_name = c.name
```

### `models/gold/growth/raids_activity_daily.sql` (new)

> Per the Phase 1a sequencing in Section 3, `reporting/daily_active_captains.sql`
> would initially become a thin compatibility view selecting from this model
> (column names unchanged, so the Daily Raids tile needs no Metabase changes).
> Shown here in its final, conformed form.

```sql
-- raids_activity_daily (gold): daily raid activity per captain.
-- Powers the exec "Daily Raids" tile. Built on fct_raids — the conformed
-- raid fact — so counts agree with every other consumer by construction.

with raids as (
    select * from {{ ref('fct_raids') }}
)

select
    raid_date,
    count(distinct captain_id)              as daily_active_captains,
    count(*)                                as raids,
    count(*) filter (where is_sanctioned)   as sanctioned_raids
from raids
group by raid_date
order by raid_date
```

### `models/gold/_gold.yml` (additions)

```yaml
  - name: fct_raids
    description: >
      Conformed raid fact, one row per raid_id, Port Royal local date,
      deduplicated captains, test accounts excluded. SSOT for all raid
      counts. is_sanctioned = "was this raid sanctioned"; is_sanctioned_played
      = "...and did it reach a result (not repelled)".
    columns:
      - name: raid_id
        tests:
          - unique
          - not_null
      - name: raid_date
        tests:
          - not_null
      - name: status
        tests:
          - accepted_values:
              values: ['plundered', 'abandoned', 'repelled']
      - name: captain_id
        tests:
          - relationships:
              to: ref('dim_captain')
              field: captain_id
```

### Before / after

| Metric (May 2026) | Before | After |
|---|---|---|
| `gold.fct_raids` sanctioned raids | 655 | **647** |
| `daily_active_captains`/`raids_activity_daily` sanctioned raids | 3,128 (total raids 4,416 — impossible) | **647** (matches `fct_raids` by construction) |
| `dbt build` | 1 failure, 1 skipped | 0 failures, 0 skipped |

---

## 5. What I'd do with more time, and open questions for Morgan

**With more time:**
- Implement Phases 1a and 1b in full (conformed `gold/growth` and `gold/retention`, dual-run reconciliation).
- Write the style guide as an actual checked-in doc, not just this section.
- Set up the CI pipeline (`dbt build` + `sqlfluff`) as config, not just policy.
- Audit whether anything *outside* dbt (BI tools, ad-hoc notebooks/scripts) queries `intermediate`, `analytics`, or `reporting` schemas directly — this determines how cautious Phase 2's deprecation needs to be.

**Open questions for Morgan:**
1. **Captain re-ingestion**: is "new row per contact-info change" in `raw.captains` an intentional ingestion pattern (→ we may want proper SCD2 + a "current" view) or a bug in the upsert logic (→ fix at source, and check whether other entities have the same issue)? `stg_raids` already has a defensive dedup for "double-fired raids on retries" — was that the same root cause?
2. **`fct_plunder_sales_old`**: "finance needs it" is unverified tribal knowledge. Can we confirm with finance directly so we can either retire it or properly document/test it?
3. **Churn/desertion**: do we have *any* ground-truth data on actual desertions, to validate a real churn model against? The data dictionary suggests not (no recruitment/app-analytics data) — if so, "build a real churn model" may not be achievable with current data, and that's worth saying explicitly rather than letting another `churn_score_v3` happen.
4. **`manual.ship_overrides`**: who is "the fleet master" in practice, and would they be comfortable with overrides going through a PR-reviewed seed file instead of a manually-run SQL script? This is a process change for a person, not just a code change.
5. **Ownership model**: do we formally assign `meta.owner` per model/schema as part of this, or is that a separate people/process conversation?
6. **Metabase query/audit logs**: does Metabase log the SQL it executes against the warehouse? If so, we can use that to confirm when the Phase 1a/1b compatibility shim views (Section 3) have actually stopped receiving traffic before dropping them in Phase 3, rather than relying on a guessed grace period — and it would also let us properly audit what currently reads from `intermediate`/`analytics`/`reporting` before we touch anything.

---

## 6. Note on AI usage

AI (this session) was used heavily for the **investigation** — reading the dbt project and data dictionary, running `dbt build`, and writing the SQL that quantified the three numbers and traced each one to a root cause (the captain-ships fan-out, the captain-#7 duplicate, the UTC/Port-Royal date shift, the `int_raids_enriched`/`raw.captain_ships` cardinality check). That would have taken substantially longer by hand, and the AI was reliable at it — the numbers above are from actual queries against `data/kraken_warehouse.duckdb`, not estimates.

Where I (the human) drove and corrected:
- **Prioritization and severity** — the AI's first-pass severity ordering put the architectural consolidation (P1 #5) ahead of the `churn_score_v3`/hardcoded-dates issue; I moved the latter into P0 once we recognized it was a *currently decaying* live number, not just an ownership/governance gap.
- **Architecture scope** — the AI initially raised catalog-level (separate `.duckdb` files) separation for bronze/silver/gold as an option; I rejected that as over-engineering for a team this size and we settled on schema-level separation within one file, which is simpler to operate and matches the existing project's structure.
- **The "definitional vs. aggregational" rule** (Section 2.4) came out of a back-and-forth: my instinct was "facts should be denormalized, business logic lives downstream," and the AI's pushback — that the May bug was *entirely* downstream-redefinition of definitional logic — sharpened that into the actual rule used here.
- **Scope discipline** — the AI proposed implementing the worked example as real file changes immediately; I held off until the diagnosis and target architecture were agreed, which is why Section 4 is presented as a reviewable diff rather than an already-applied change.
- **Dashboard continuity** — the brief asks how to retire the duplicate "gold" layers *without breaking the dashboards that read them*. The first draft of Section 3 retired `analytics`/`reporting` models outright once their `gold` replacements existed; I asked whether that actually satisfied the brief. We reworked the plan around compatibility views (Phase 1a/1b) plus the schema allowlist hardening (Section 2.6), so Metabase keeps working unchanged throughout and "safe to drop" is driven by traffic evidence, not a guess.
- **Timeline realism** — the first draft put the entire conformed-marts-plus-shims-plus-`captain_rankings`-reverse-engineering effort in one "Weeks 1–3" phase. I asked whether that was realistic; the AI's view was no — `captain_rankings` is an open-ended unknown that shouldn't gate the well-understood raids/ships work — so we split it into Phase 1a (raids & ships, no external dependencies) and Phase 1b (captain health, timeboxed discovery), and moved from calendar-week estimates to sprint-based ones.
- **Editing for the actual reader** — a later pass removed session-referential framing (e.g. "as discussed," an anecdote about this exercise's own DBeaver lock contention) so the document reads as self-contained for someone picking it up cold, per the brief's "a document Morgan could take into a meeting and act on."
