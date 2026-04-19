{{ config(materialized="view") }}

select *
from {{ source('raw', 'entsoe_prices') }}
where timestamp is not null and price_eur_mwh is not null
