-- captain_health_dashboard (reporting): powers the retention dashboard —
-- desertion risk and standing per captain.

with captains as (
    select * from {{ ref('dim_captain') }}
),

churn as (
    select * from {{ ref('churn_score_v3') }}
),

c360 as (
    select * from {{ ref('captain_360') }}
)

select
    cap.captain_id,
    cap.handle,
    cap.parley_address,
    cap.home_port,
    ch.desertion_probability,
    ch.last_raid_date,
    c.sanctioned_plunders
from captains cap
left join churn ch on cap.captain_id = ch.captain_id
left join c360 c   on cap.captain_id = c.captain_id
