-- stg_captains: cleaned captain records.
-- TODO: source occasionally re-ingests a captain after a contact change;
-- revisit whether we need to dedup here.

select
    captain_id,
    handle,
    parley_address,
    home_port,
    signed_articles_at,
    preferred_flag,
    is_test_account
from {{ source('raw', 'captains') }}
