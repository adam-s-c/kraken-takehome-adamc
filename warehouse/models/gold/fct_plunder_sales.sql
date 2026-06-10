-- fct_plunder_sales (gold): one row per plunder sale.
select
    sale_id,
    captain_id,
    good,
    amount_poe,
    status,
    sold_at_utc,
    case when status = 'settled' then amount_poe else 0 end as net_revenue_poe
from {{ ref('stg_plunder_sales') }}
