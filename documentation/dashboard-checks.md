# Executive overview checks

Clear all selections. Set Year and Product Category to All. Change only the Sales Channel slicer and compare the results with the SQL checks in [channel_checks.sql](../tests/channel_checks.sql).

| Channel | Sales displayed in millions | Distinct orders | Units | Average order value |
|---|---:|---:|---:|---:|
| All | 109.85 | 31,465 | 274,914 | 3,491.07 |
| Online | 29.36 | 27,659 | 60,398 | 1,061.45 |
| Offline | 80.49 | 3,806 | 214,516 | 21,147.58 |

The Online and Offline card checks matched the expected values. With no filters, the buyer count is 19,119. Use the distinct customer count from the channel query for filtered comparisons.

## Core DAX measures

Create each measure separately in FactSales.

```dax
Total Sales = SUM(FactSales[line_total])

Total Orders = DISTINCTCOUNT(FactSales[sales_order_id])

Total Units Sold = SUM(FactSales[order_qty])

Total Customers = DISTINCTCOUNT(FactSales[customer_id])

Average Order Value = DIVIDE([Total Sales], [Total Orders])
```

## Additional checks to run

- Select a year and compare its monthly values against gold.monthly_sales. Avoid using partial boundary months for growth comparisons.
- Select Bikes and verify the product ranking responds. With a category filter, average order value measures selected lines per order containing that category.
- Clear the filters and confirm the dashboard returns to the All row.
