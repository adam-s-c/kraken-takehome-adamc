-- stg_raids: cleaned raid events, enriched with captain attributes and
-- converted to Port Royal time for reporting.

with raids as (
    select * from {{ source('raw', 'raids') }}
),

captains as (
    select * from {{ ref('stg_captains') }}
),

-- guard against double-fired raids on logbook retries (added by a previous owner)
deduped as (
    select *,
        row_number() over (partition by raid_id order by started_at_utc) as rn
    from raids
)

select
    r.raid_id,
    r.captain_id,
    r.rival_captain_id,
    r.raid_ship_id,

    r.started_at_utc,
    -- convert to Port Royal time for reporting
    (r.started_at_utc at time zone 'UTC' at time zone 'America/Jamaica') as started_at_local,
    cast((r.started_at_utc at time zone 'UTC' at time zone 'America/Jamaica') as date) as raid_date,

    r.status,
    r.is_sanctioned,
    r.victor_captain_id,

    case
        when r.is_sanctioned and r.status = 'plundered' then true
        else false
    end as counts_for_leaderboard,

    c.home_port,
    c.preferred_flag,
    c.is_test_account

from deduped r
left join captains c on r.captain_id = c.captain_id
where r.rn = 1
