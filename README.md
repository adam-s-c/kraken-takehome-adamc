# Staff Analytics Engineer
## Take-Home Exercise

Welcome, and thanks for taking the time to do this.

This exercise should take about **90 minutes**, and you're expected to use AI
tooling to move fast (more on that below).

If you hit 90 minutes and aren't finished, stop. We care far more about how you
think than about how much you produced. A sharp two-page plan beats a
half-finished refactor.

The setting is a pirate fleet, to keep the domain light. The mess, however, is
real — it's a faithful reproduction of the kinds of problems that accrete in a
warehouse that grew faster than anyone could maintain it. The data stack itself
(dbt, DuckDB, Metabase) is an ordinary, modern one.

## The Scenario

You've just joined **The Kraken Trading Co.** — a pirate raiding-and-trading
fleet out of Port Royal — as the Staff Analytics Engineer. There's a small data
team, a dbt project, a DuckDB warehouse, Metabase on top, and a lot of history.

On your first morning you get this Slack from Morgan, the Head of Data:

> Morning, and welcome! 👋
>
> Your timing is *perfect*. Yesterday the Captain asked a simple question in the
> war-council review — "how many sanctioned raids did we run in May?" — and got
> **three different numbers** from three different dashboards. One of them was
> clearly nonsense (it was bigger than our total raid count). Not a great look in
> front of the whole table.
>
> This is the symptom, not the disease. The warehouse has grown organically for
> two years. We've got a `gold` schema, but also an `analytics` schema and a
> `reporting` schema that all kind of do the same thing. There's an
> `experiments` schema that I'm pretty sure has stuff the exec dashboards
> actually depend on. There are objects in the database that aren't in dbt at
> all. The `dbt build` has been red for weeks and the team just runs `dbt run`
> to get around it.
>
> I don't need you to fix everything today — I need you to tell me **what's
> actually wrong, what we do about it, and in what order**. I want to take a
> credible plan to the Captain on Friday.
>
> Have a dig through the project and the warehouse. Bring me your read.
>
> Morgan

That's the brief. It's deliberately open. Scoping it is part of the exercise.

## What We're Actually Asking

This is a **diagnosis, design, and strategy** exercise, not a "refactor the
whole thing" exercise. We want to see how a senior modeller reasons about a
warehouse they've inherited: what they notice, how they prioritise, what target
state they'd steer toward, and how they'd get there without breaking the
business along the way.

## What to Deliver

Submit a git repo or zip. The **primary deliverable is a written design
document** (`writeup.md` or a PDF/deck — your call). At a minimum:

1. **Current-state assessment.** The problems you found, each with a severity
   and a one-line *business* impact. Prioritised — don't just list everything
   flat. We want to see what you'd touch first and what you'd consciously leave
   alone for now.

2. **Target-state design.** The layered architecture you'd steer toward — naming,
   schema/layer responsibilities, a single source of truth for the contested
   metrics, ownership, testing/governance. A diagram (even ASCII or Mermaid) is
   welcome. Be opinionated.

3. **Migration plan.** How you get from here to there *without* a big-bang
   rewrite. Sequencing, how you retire the duplicate "gold" layers without
   breaking the dashboards that read them, what you'd put in place to stop this
   recurring.

4. **One worked example (optional but encouraged).** Pick one slice and show the
   standard you'd hold the team to — e.g. a single conformed raid fact that
   resolves the "how many sanctioned raids in May" disagreement, with tests. A
   real `.sql` model in the project, or just the code in your write-up. You do
   **not** need to refactor everything; one well-chosen example says more than
   ten rushed ones.

5. **What you'd do with more time, and the open questions** you'd take to Morgan.

There's no single right answer. We're evaluating judgement, prioritisation, and
the quality of your reasoning — not how many files you changed.

## Setup

You'll need:

- Python 3.10–3.13 (3.14 has a known `dbt-duckdb` incompatibility)
- A virtual environment: `python3 -m venv .venv && source .venv/bin/activate`
- `pip install dbt-duckdb duckdb`

The dbt project lives in `warehouse/`. The warehouse is a DuckDB file at
`data/kraken_warehouse.duckdb`, already built. From inside `warehouse/`:

```bash
cd warehouse
dbt run      # builds the models (this is what the team actually runs)
dbt build    # builds + tests — heads up, this is currently RED
```

You can query the warehouse directly with the DuckDB CLI or Python:

```python
import duckdb
con = duckdb.connect("data/kraken_warehouse.duckdb", read_only=True)
con.sql("select * from gold.fct_raids limit 5")
```

Read `DATA_DICTIONARY.md` before you start — it describes the layers as they
exist today, warts and all, and passes on the "tribal knowledge" you'd get from
the team.

## Using AI

You're welcome — encouraged — to use AI tools. We do too, and 90 minutes assumes
you are. AI is very good at reading a project like this quickly and drafting
fixes. It is much worse at deciding *which* fixes matter, what order to do them
in, and what the right target architecture is for a team of this size. That
judgement is exactly what we're hiring for, so that's where your time should go.

In your write-up, include a short note on where AI helped and where you
overrode or corrected it. The in-person round includes unaided modelling, so
treat this as a thinking-and-communication exercise.

## What We're Looking For

- A clear-eyed diagnosis that separates the critical from the cosmetic
- A target architecture you can defend, appropriate for a small team
- A migration path that a real team could actually execute without downtime
- Code (where you write it) that sets a standard others would follow
- A document Morgan could take into a meeting and act on

Good luck. We're looking forward to the conversation.
