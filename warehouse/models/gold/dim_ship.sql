-- dim_ship (gold): ship attributes plus the fleet master's banned/nerfed
-- overrides from manual.ship_overrides.

with ships as (
    select * from {{ ref('stg_ships') }}
),

overrides as (
    select * from {{ source('manual', 'ship_overrides') }}
)

select
    s.ship_id,
    s.ship_name,
    s.length_m,
    s.burden_tons,
    s.is_legendary,
    coalesce(o.is_banned, false)      as is_banned,
    coalesce(o.power_adjustment, 0)   as power_adjustment
from ships s
left join overrides o on s.ship_id = o.ship_id
