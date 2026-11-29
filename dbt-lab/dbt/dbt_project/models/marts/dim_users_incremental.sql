-- Classic incremental model: on each run only rows new/changed since the
-- last run (by updated_at) are merged in, matched on user_id.
{{
    config(
        materialized='incremental',
        unique_key='user_id',
        incremental_strategy='delete+insert'
    )
}}

select
    user_id,
    user_name,
    email,
    created_at,
    updated_at
from {{ ref('stg_users') }}

{% if is_incremental() %}
where updated_at > (select max(updated_at) from {{ this }})
{% endif %}
