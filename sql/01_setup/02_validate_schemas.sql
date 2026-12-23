--query 1: Display project schemas and their owners
SELECT schema_name,schema_owner
FROM information_schema.schemata
WHERE schema_name IN ('bronze', 'silver', 'gold','staging') ORDER BY schema_name ASC;
--query 2 : count project schemas
SELECT COUNT(*) AS TOTAL_SCHEMAS
FROM information_schema.schemata
WHERE schema_name IN ('bronze', 'silver', 'gold','staging');
