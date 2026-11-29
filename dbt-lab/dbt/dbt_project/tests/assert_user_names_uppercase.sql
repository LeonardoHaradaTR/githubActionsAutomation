-- Singular test: returns rows that violate the rule (test fails if any).
select user_id, user_name
from {{ ref('dim_users_incremental') }}
where user_name <> upper(user_name)
