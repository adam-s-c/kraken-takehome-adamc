-- raids_fact (analytics): raid activity per captain per day.
-- Built by the growth team for their funnels.

{{ config(materialized='incremental') }}

select
    captain_id                                  as buccaneer_id,
    cast(started_at_utc as date)                as activity_date,
    count(*)                                    as raids,
    count(*) filter (where is_sanctioned)       as sanctioned_raids,
    count(*) filter (where status = 'plundered') as plundered_raids
from raw.raids
{% if is_incremental() %}
where cast(started_at_utc as date) > (select max(activity_date) from {{ this }})
{% endif %}
group by 1, 2
