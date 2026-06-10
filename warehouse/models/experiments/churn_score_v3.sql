-- churn_score_v3
-- EXPERIMENTAL — do not depend on this in production.  (owner: anne, 2025-07)
-- Anne left, Aug 2025.

with last_raid as (
    select
        captain_id,
        max(raid_date)   as last_raid_date,
        count(*)         as lifetime_raids
    from {{ ref('stg_raids') }}
    group by captain_id
)

select
    captain_id,
    last_raid_date,
    lifetime_raids,
    case
        when last_raid_date < date '2026-05-10' and lifetime_raids < 20 then 0.91
        when last_raid_date < date '2026-05-20' then 0.55
        else 0.18
    end as desertion_probability
from last_raid
