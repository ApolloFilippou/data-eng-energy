{{ config(materialized="view") }}

with generation as (
  select
    country_code,
    timestamp,
    generation_mw
  from {{ ref('stg_generation') }}
),

prices as (
  select
    country_code,
    timestamp,
    price_eur_mwh
  from {{ ref('stg_prices') }}
)

select
  gen.country_code,
  gen.timestamp,
  gen.generation_mw,
  prices.price_eur_mwh
from generation gen
left join prices using (country_code, timestamp)
