
  
  create view "warehouse"."raw"."stg_prices__dbt_tmp" as (
    

select *
from "warehouse"."raw"."entsoe_prices"
where timestamp is not null and price_eur_mwh is not null
  );
