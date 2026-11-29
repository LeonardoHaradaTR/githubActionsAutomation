-- Simple transformation: user name to upper case.
select
    id as user_id,
    upper(user_name) as user_name,
    email,
    created_at,
    updated_at
from {{ source('raw', 'users') }}
