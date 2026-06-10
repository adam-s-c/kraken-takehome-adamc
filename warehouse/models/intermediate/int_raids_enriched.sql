-- int_raids_enriched: the enriched raid grain the marts build on.
-- One row per raid, with the ship used and its class.

with raids as (
    select * from {{ ref('stg_raids') }}
),

fleet as (
    select * from {{ source('raw', 'captain_ships') }}
),

primary_class as (
    select ship_id, class_name
    from {{ source('raw', 'ship_class_map') }}
    where slot = 1
),

classes as (
    select * from {{ ref('class_snapshot') }}
)

select
    r.raid_id,
    r.captain_id,
    r.raid_date,
    r.status,
    r.is_sanctioned,
    r.counts_for_leaderboard,
    f.ship_id         as fleet_ship_id,
    pc.class_name     as ship_class,
    c.id              as class_id
from raids r
left join fleet f          on r.captain_id = f.captain_id
left join primary_class pc on f.ship_id = pc.ship_id
left join classes c        on pc.class_name = c.name
