-- captain_360 (analytics): a single view of the captain — profile, contact,
-- and sanctioned-plunder count.

with captains as (
    select * from {{ ref('stg_captains') }}
)

select
    c.captain_id,
    c.handle,
    c.parley_address,
    c.home_port,
    c.preferred_flag,
    coalesce(r.sanctioned_plunders, 0) as sanctioned_plunders,
    r.last_raid_utc
from captains c
left join legacy.captain_rankings r on c.captain_id = r.captain_id
