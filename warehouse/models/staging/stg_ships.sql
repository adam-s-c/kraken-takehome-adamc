-- stg_ships: light clean of the static ship registry.

select
    ship_id,
    ship_name,
    length_m,
    burden_tons,
    is_legendary
from {{ source('raw', 'ships') }}
