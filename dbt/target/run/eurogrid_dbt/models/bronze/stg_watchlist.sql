
  
  create view "warehouse"."raw"."stg_watchlist__dbt_tmp" as (
    

select *
from "warehouse"."raw"."watchlist"
  );
