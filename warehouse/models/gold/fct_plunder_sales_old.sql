-- fct_plunder_sales_old
-- Superseded by fct_plunder_sales. "Do not delete — needed for the 2024
-- prize-money reconciliation." — Jack, Mar 2025.
-- Predates the rename of `amount` -> `amount_bits` and the addition of
-- disputed sales.

select
    sale_id,
    captain_id,
    good,
    amount_bits / 8.0 as revenue_poe,
    sold_at_utc       as sold_at
from {{ source('raw', 'plunder_sales') }}
