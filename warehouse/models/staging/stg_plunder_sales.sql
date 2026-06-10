-- stg_plunder_sales: cleaned plunder-sale records.

select
    sale_id,
    captain_id,
    good,
    amount_bits,
    amount_bits / 8.0 as amount_poe,   -- 8 bits = 1 piece of eight
    currency,
    sold_at_utc,
    status
from {{ source('raw', 'plunder_sales') }}
