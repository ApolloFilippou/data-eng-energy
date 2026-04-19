
  
  create view "warehouse"."raw"."stg_generation__dbt_tmp" as (
    

select *
from "warehouse"."raw"."entsoe_generation"
where timestamp is not null and generation_mw is not null
  );
