
    
    select
      count(*) as failures,
      count(*) != 0 as should_warn,
      count(*) != 0 as should_error
    from (
      
    
  
    
    



select country_code
from "warehouse"."raw"."price_vs_generation"
where country_code is null



  
  
      
    ) dbt_internal_test