/* ============================================================
   1. Top 20 Completed Orders by Value
   Short Writeup: Retrieves the highest‑value completed orders.
============================================================ */

-- QUERY
SELECT TOP 20
    fo.order_id,
    fo.order_date,
    dc.customer_name,
    de.employee_name AS sales_rep_name,
    fo.order_total
FROM fact_orders AS fo
INNER JOIN dim_customer AS dc
    ON fo.customer_id = dc.customer_id
INNER JOIN dim_employee AS de
    ON fo.sales_rep_id = de.employee_id
WHERE fo.order_status = 'Completed'
ORDER BY fo.order_total DESC;

-- OUTPUT
-- order_id | order_date | customer_name | sales_rep_name | order_total
--


/* ============================================================
   2. Customers Who Registered but Never Bought
   Short Writeup: Lists customers with no purchase history.
============================================================ */

-- QUERY
SELECT
    dc.customer_id,
    dc.customer_name,
    dc.signup_date
FROM dim_customer AS dc
WHERE NOT EXISTS (
    SELECT 1
    FROM fact_orders AS fo
    WHERE fo.customer_id = dc.customer_id
);

-- OUTPUT
-- customer_id | customer_name | signup_date
-- 


/* ============================================================
   3. Top 3 Products per Category by Completed Revenue
   Short Writeup: Ranks products by revenue within each category.
============================================================ */

-- QUERY
WITH product_revenue AS (
    SELECT
        dc.category_name,
        dp.product_name,
        SUM(foi.line_amount) AS total_revenue,
        RANK() OVER (
            PARTITION BY dc.category_name
            ORDER BY SUM(foi.line_amount) DESC
        ) AS revenue_rank
    FROM fact_order_items AS foi
    INNER JOIN fact_orders AS fo
        ON foi.order_id = fo.order_id
    INNER JOIN dim_product AS dp
        ON foi.product_id = dp.product_id
    INNER JOIN dim_category AS dc
        ON dp.category_id = dc.category_id
    WHERE fo.order_status = 'Completed'
    GROUP BY
        dc.category_name,
        dp.product_name
)
SELECT
    category_name,
    product_name,
    total_revenue,
    revenue_rank
FROM product_revenue
WHERE revenue_rank <= 3
ORDER BY category_name, revenue_rank;

-- OUTPUT
-- category_name | product_name | total_revenue | revenue_rank
-- 


/* ============================================================
   4. Monthly Revenue Trend + Running Total + MoM %
   Short Writeup: Shows monthly revenue with running totals and MoM change.
============================================================ */

-- QUERY
WITH monthly_rev AS (
    SELECT
        CONVERT(char(7), order_date, 126) AS order_month,
        SUM(order_total) AS monthly_revenue
    FROM fact_orders
    WHERE order_status = 'Completed'
    GROUP BY CONVERT(char(7), order_date, 126)
),
final AS (
    SELECT
        order_month,
        monthly_revenue,
        SUM(monthly_revenue) OVER (
            ORDER BY order_month
        ) AS running_total,
        LAG(monthly_revenue) OVER (
            ORDER BY order_month
        ) AS prev_month_revenue
    FROM monthly_rev
)
SELECT
    order_month,
    monthly_revenue,
    running_total,
    CASE 
        WHEN prev_month_revenue IS NULL THEN NULL
        ELSE (monthly_revenue - prev_month_revenue) * 1.0 / prev_month_revenue
    END AS mom_pct_change
FROM final
ORDER BY order_month;

-- OUTPUT
-- order_month | monthly_revenue | running_total | mom_pct_change
-- 


/* ============================================================
   5. Customer Quartiles by Lifetime Completed Spend
   Short Writeup: Splits customers into quartiles based on spend.
============================================================ */

-- QUERY
WITH customer_spend AS (
    SELECT
        dc.customer_id,
        dc.customer_name,
        SUM(fo.order_total) AS lifetime_spend
    FROM dim_customer AS dc
    LEFT JOIN fact_orders AS fo
        ON dc.customer_id = fo.customer_id
        AND fo.order_status = 'Completed'
    GROUP BY dc.customer_id, dc.customer_name
),
quartiled AS (
    SELECT
        customer_id,
        lifetime_spend,
        NTILE(4) OVER (ORDER BY lifetime_spend) AS spend_quartile
    FROM customer_spend
)
SELECT
    spend_quartile,
    COUNT(*) AS customer_count,
    AVG(lifetime_spend) AS avg_lifetime_spend
FROM quartiled
GROUP BY spend_quartile
ORDER BY spend_quartile;

-- OUTPUT
-- spend_quartile | customer_count | avg_lifetime_spend
-- 


/* ============================================================
   6. Recursive Category Subtree Under “Computers”
   Short Writeup: Builds full category hierarchy under Computers.
============================================================ */

-- QUERY
WITH RECURSIVE cat_tree AS (
    SELECT
        dc.category_id,
        dc.category_name,
        dc.parent_category_id,
        0 AS depth_level,
        CAST(dc.category_name AS NVARCHAR(MAX)) AS category_path
    FROM dim_category AS dc
    WHERE dc.category_name = 'Computers'

    UNION ALL

    SELECT
        child.category_id,
        child.category_name,
        child.parent_category_id,
        ct.depth_level + 1 AS depth_level,
        CAST(ct.category_path + ' → ' + child.category_name AS NVARCHAR(MAX)) AS category_path
    FROM dim_category AS child
    INNER JOIN cat_tree AS ct
        ON child.parent_category_id = ct.category_id
)
SELECT
    category_id,
    category_name,
    depth_level,
    category_path
FROM cat_tree
ORDER BY depth_level, category_name;

-- OUTPUT
-- category_id | category_name | depth_level | category_path
-- 


/* ============================================================
   7. Roll Up Performance Across Org Chart
   Short Writeup: Aggregates revenue across employee hierarchy.
============================================================ */

-- QUERY
WITH emp_tree AS (
    SELECT
        e.employee_id AS root_id,
        e.employee_id AS descendant_id
    FROM dim_employee AS e

    UNION ALL

    SELECT
        et.root_id,
        child.employee_id AS descendant_id
    FROM emp_tree AS et
    INNER JOIN dim_employee AS child
        ON child.manager_id = et.descendant_id
),
revenue AS (
    SELECT
        fo.sales_rep_id,
        SUM(fo.order_total) AS rep_revenue
    FROM fact_orders AS fo
    WHERE fo.order_status = 'Completed'
    GROUP BY fo.sales_rep_id
)
SELECT
    e.employee_id,
    e.employee_name,
    e.role,
    SUM(r.rep_revenue) AS team_total_revenue
FROM emp_tree AS et
INNER JOIN dim_employee AS e
    ON et.root_id = e.employee_id
LEFT JOIN revenue AS r
    ON et.descendant_id = r.sales_rep_id
GROUP BY
    e.employee_id,
    e.employee_name,
    e.role
ORDER BY team_total_revenue DESC;

-- OUTPUT
-- employee_id | employee_name | role | team_total_revenue
-- 


/* ============================================================
   8. MERGE Incremental Load into fact_orders
   Short Writeup: Performs upsert of incremental order feed.
============================================================ */

-- QUERY
SELECT COUNT(*) AS before_count
FROM fact_orders;

MERGE fact_orders AS tgt
USING stg_orders_incr AS src
    ON tgt.order_id = src.order_id
WHEN MATCHED THEN
    UPDATE SET
        tgt.order_status = src.order_status,
        tgt.order_total  = src.order_total
WHEN NOT MATCHED BY TARGET THEN
    INSERT (order_id, order_date, customer_id, sales_rep_id, order_status, order_total)
    VALUES (src.order_id, src.order_date, src.customer_id, src.sales_rep_id, src.order_status, src.order_total);

SELECT COUNT(*) AS after_count
FROM fact_orders;

SELECT TOP 20 *
FROM fact_orders AS fo
JOIN stg_orders_incr AS s
    ON fo.order_id = s.order_id
WHERE fo.order_status = s.order_status
  AND fo.order_total  = s.order_total
ORDER BY fo.order_id;

-- OUTPUT
-- before_count | after_count | sample rows
-- 


/* ============================================================
   9. MERGE Change‑Feed Into dim_product (I/U/D)
   Short Writeup: Applies insert/update/delete from CDC feed.
============================================================ */

-- QUERY
SELECT 
    (SELECT COUNT(*) FROM dim_product) AS before_count,
    (SELECT COUNT(*) FROM cdc_product_changes) AS change_feed_rows;

MERGE dim_product AS tgt
USING cdc_product_changes AS src
    ON tgt.product_id = src.product_id

WHEN MATCHED AND src.operation = 'U' THEN
    UPDATE SET
        tgt.product_name = src.product_name,
        tgt.category_id  = src.category_id,
        tgt.unit_price   = src.unit_price,
        tgt.unit_cost    = src.unit_cost,
        tgt.launch_date  = src.launch_date

WHEN MATCHED AND src.operation = 'D' THEN
    DELETE

WHEN NOT MATCHED BY TARGET AND src.operation = 'I' THEN
    INSERT (product_id, product_name, category_id, unit_price, unit_cost, launch_date)
    VALUES (src.product_id, src.product_name, src.category_id, src.unit_price, src.unit_cost, src.launch_date);

SELECT COUNT(*) AS after_count
FROM dim_product;

SELECT *
FROM dim_product
WHERE product_id IN (
    SELECT product_id FROM cdc_product_changes WHERE operation = 'I'
);

SELECT *
FROM dim_product AS dp
JOIN cdc_product_changes AS cdc
    ON dp.product_id = cdc.product_id
WHERE cdc.operation = 'U';

SELECT product_id
FROM cdc_product_changes
WHERE operation = 'D'
AND product_id NOT IN (SELECT product_id FROM dim_product);

-- OUTPUT
-- before_count | after_count | inserted | updated | deleted
-- 


/* ============================================================
   10. Performance Fix: Rewrite + Index
   Short Writeup: Optimized query with supporting indexes.
============================================================ */

-- QUERY
WITH lifetime AS (
    SELECT
        o2.customer_id,
        SUM(oi.line_amount) AS lifetime_value
    FROM fact_order_items AS oi
    JOIN fact_orders AS o2
        ON o2.order_id = oi.order_id
    WHERE o2.order_status = 'Completed'
    GROUP BY o2.customer_id
),
orders_2024 AS (
    SELECT
        customer_id,
        COUNT(*) AS orders_2024
    FROM fact_orders
    WHERE order_date >= '2024-01-01'
      AND order_date <  '2025-01-01'
    GROUP BY customer_id
)
SELECT
    o.customer_id,
    o.orders_2024,
    l.lifetime_value
FROM orders_2024 AS o
LEFT JOIN lifetime AS l
    ON o.customer_id = l.customer_id;

CREATE INDEX ix_fact_orders_date_customer
ON fact_orders(order_date, customer_id)
INCLUDE (order_status, order_total);

CREATE INDEX ix_fact_order_items_order
ON fact_order_items(order_id)
INCLUDE (line_amount);

-- OUTPUT
-- customer_id | orders_2024 | lifetime_value
-- 


/* ============================================================
   11. Longest Consecutive Monthly Streak per Customer
   Short Writeup: Finds longest uninterrupted monthly buying streak.
============================================================ */

-- QUERY
WITH cat_tree AS (
    -- Anchor: the 'Computers' category
    SELECT
        dc.category_id,
        dc.category_name,
        dc.parent_category_id,
        0 AS depth_level,
        CAST(dc.category_name AS NVARCHAR(MAX)) AS category_path
    FROM dim_category AS dc
    WHERE dc.category_name = 'Computers'

    UNION ALL

    -- Recursive part
    SELECT
        child.category_id,
        child.category_name,
        child.parent_category_id,
        ct.depth_level + 1 AS depth_level,
        CAST(ct.category_path + N' → ' + child.category_name AS NVARCHAR(MAX)) AS category_path
    FROM dim_category AS child
    INNER JOIN cat_tree AS ct
        ON child.parent_category_id = ct.category_id
)
SELECT
    category_id,
    category_name,
    depth_level,
    category_path
FROM cat_tree
ORDER BY depth_level, category_name;


-- OUTPUT
-- customer_id | customer_name | longest_streak_months
-- 

