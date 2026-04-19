{{ config(materialized="view") }}

select *
from {{ source('raw', 'entsoe_generation') }}
where timestamp is not null and generation_mw is not null
