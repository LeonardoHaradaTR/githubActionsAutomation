-- Microbatch incremental model (dbt-core >= 1.9): dbt splits the run into one
-- query per day, filtering the upstream source on its event_time automatically.
-- No is_incremental() logic is needed here.
{{
    config(
        materialized='incremental',
        incremental_strategy='microbatch',
        event_time='event_time',
        unique_key='event_id',
        batch_size='day',
        begin='2026-11-20',
        lookback=1
    )
}}

select
    event_id,
    user_id,
    event_type,
    event_time
from {{ source('raw', 'user_events') }}
