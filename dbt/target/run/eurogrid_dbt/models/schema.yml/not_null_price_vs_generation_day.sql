
    
    select
      count(*) as failures,
      count(*) != 0 as should_warn,
      count(*) != 0 as should_error
    from (
      
    
  
    
    



select day
from "warehouse"."raw"."price_vs_generation"
where day is null



  
  
      
    ) dbt_internal_test