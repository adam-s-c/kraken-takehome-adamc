-- matchmaking_test_v7
-- Spike: pairing captains against rivals of comparable strength. (v7)

select
    captain_id,
    count(*)                              as raids,
    avg(case when victor_captain_id = captain_id then 1.0 else 0.0 end) as win_rate
from {{ ref('stg_raids') }}
where is_sanctioned
group by captain_id
