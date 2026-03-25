{{ config(materialized="view") }}

select *
from {{ source('raw', 'entsoe_generation') }}
