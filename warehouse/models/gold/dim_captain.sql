-- dim_captain (gold): one row per captain, with profile and contact details.

with captains as (
    select * from {{ ref('stg_captains') }}
)

select
    captain_id,
    captain_id as captain_key,
    handle,
    parley_address,
    home_port,
    preferred_flag,
    signed_articles_at,
    is_test_account
from captains
