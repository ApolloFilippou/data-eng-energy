
  
  create view "warehouse"."raw"."silver_energy__dbt_tmp" as (
    

with generation as (
  select
    country_code,
    timestamp,
    generation_mw
  from "warehouse"."raw"."stg_generation"
),

prices as (
  select
    country_code,
    timestamp,
    price_eur_mwh
  from "warehouse"."raw"."stg_prices"
)

select
  gen.country_code,
  gen.timestamp,
  gen.generation_mw,
  prices.price_eur_mwh
from generation gen
left join prices using (country_code, timestamp)
  );
