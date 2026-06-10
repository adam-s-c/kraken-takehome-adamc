-- daily_active_captains (reporting): powers the exec "Daily Raids" board tile.

with enriched as (
    select * from {{ ref('int_raids_enriched') }}
)

select
    raid_date,
    count(distinct captain_id)                             as daily_active_captains,
    count(*)                                               as raids,
    count(*) filter (where is_sanctioned)                  as sanctioned_raids
from enriched
group by raid_date
order by raid_date
