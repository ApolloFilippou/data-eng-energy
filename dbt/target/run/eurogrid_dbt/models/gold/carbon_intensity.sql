
  
    
    

    create  table
      "warehouse"."raw"."carbon_intensity__dbt_tmp"
  
    as (
      

-- Carbon intensity calculation based on generation mix
-- Uses simplified emission factors (g CO2 / kWh):
-- Coal: 820, Gas: 490, Oil: 650, Nuclear: 12, Wind: 11, Solar: 48, Hydro: 24

with fuel_mix as (
  select
    country_code,
    timestamp,
    fuel_type,
    generation_mw,
    case
      when lower(fuel_type) like '%coal%' then 820
      when lower(fuel_type) like '%gas%' then 490
      when lower(fuel_type) like '%oil%' then 650
      when lower(fuel_type) like '%nuclear%' then 12
      when lower(fuel_type) like '%wind%' then 11
      when lower(fuel_type) like '%solar%' then 48
      when lower(fuel_type) like '%hydro%' then 24
      else 100  -- default unknown
    end as emission_factor_g_per_kwh
  from "warehouse"."raw"."entsoe_generation_by_fuel"
),

total_generation as (
  select
    country_code,
    timestamp,
    sum(generation_mw) as total_generation_mw
  from fuel_mix
  group by country_code, timestamp
),

carbon_calcs as (
  select
    fm.country_code,
    fm.timestamp,
    fm.fuel_type,
    fm.generation_mw,
    fm.emission_factor_g_per_kwh,
    (fm.generation_mw / tg.total_generation_mw) as fuel_share,
    (fm.generation_mw / tg.total_generation_mw * fm.emission_factor_g_per_kwh) as carbon_contribution
  from fuel_mix fm
  join total_generation tg using (country_code, timestamp)
  where tg.total_generation_mw > 0
)

select
  country_code,
  timestamp,
  sum(carbon_contribution) as carbon_intensity_g_per_kwh,
  sum(case when lower(fuel_type) like '%coal%' then fuel_share else 0 end) as coal_share,
  sum(case when lower(fuel_type) like '%gas%' then fuel_share else 0 end) as gas_share,
  sum(case when lower(fuel_type) like '%nuclear%' then fuel_share else 0 end) as nuclear_share,
  sum(case when lower(fuel_type) like '%wind%' then fuel_share else 0 end) as wind_share,
  sum(case when lower(fuel_type) like '%solar%' then fuel_share else 0 end) as solar_share,
  sum(case when lower(fuel_type) like '%hydro%' then fuel_share else 0 end) as hydro_share
from carbon_calcs
group by country_code, timestamp
order by country_code, timestamp
    );
  
  