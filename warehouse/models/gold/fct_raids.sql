-- fct_raids (gold): per-raid fact. Treated as the source of truth for raids.

{{ config(materialized='view') }}

with raids as (
    select * from {{ ref('stg_raids') }}
)

select
    raid_id,
    captain_id,
    raid_date,
    started_at_utc,
    status,
    is_sanctioned,
    victor_captain_id,
    case when is_sanctioned and status <> 'repelled' then true else false end
        as is_sanctioned_played
from raids
where not is_test_account
