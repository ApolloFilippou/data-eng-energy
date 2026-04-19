
  
    
    

    create  table
      "warehouse"."raw"."price_vs_generation__dbt_tmp"
  
    as (
      

select
  country_code,
  date(timestamp::timestamptz) as day,
  avg(generation_mw) as avg_generation_mw,
  avg(price_eur_mwh) as avg_price_eur_mwh,
  case
    when avg(generation_mw) > 0 then avg(price_eur_mwh) / avg(generation_mw)
    else null
  end as price_per_mw
from "warehouse"."raw"."silver_energy"
group by country_code, day
order by country_code, day
    );
  
  