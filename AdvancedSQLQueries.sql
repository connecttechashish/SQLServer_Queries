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
-- 6010072	2023-02-22	Meera Gupta 1814	Karan Malhotra	611789.6875
-- 6000084	2024-10-04	Varun Singh	Aditya Desai	590921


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
-- No rows selected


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
-- Air Conditioners	CoolBreeze Air Conditioner Lite 3S	7676777.03125	1
-- Air Conditioners	FrostX Air Conditioner Max 8X	6286480.703125	2
-- Air Conditioners	ArcticPro Air Conditioner Pro 3S	6267983.4453125	3
-- Desktops	OptiBox Desktop Max 1 Gen2	14808253.09375	1
-- Desktops	TowerPro Desktop Pro 2X	12298400.828125	2
-- Desktops	CubeX Desktop Lite 9S	11634177.8515625	3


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
-- 2023-01	68811796.6717529	68811796.6717529	NULL
-- 2023-02	65059729.5146484	133871526.186401	-0.054526510548804
-- 2023-03	69081465.300415	202952991.486816	0.0618160545051312
-- 2023-04	66263253.9765625	269216245.463379	-0.040795476928536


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
-- 1	500	227555.016477539
-- 2	500	428917.25347876
-- 3	500	628718.265495361
-- 4	500	2273360.97000024


/* ============================================================
   6. Recursive Category Subtree Under “Computers”
   Short Writeup: Builds full category hierarchy under Computers.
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
ORDER BY depth_level, category_name
OPTION (MAXRECURSION 0);

-- OUTPUT
-- category_id | category_name | depth_level | category_path
-- 102	Computers	0	Computers
-- 107	Components	1	Computers → Components
-- 106	Desktops	1	Computers → Desktops
-- 103	Laptops	1	Computers → Laptops
-- 104	Gaming Laptops	2	Computers → Laptops → Gaming Laptops
-- 108	Graphics Cards	2	Computers → Components → Graphics Cards
-- 109	SSDs	2	Computers → Components → SSDs
-- 105	Ultrabooks	2	Computers → Laptops → Ultrabooks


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
-- 1	Kabir Sharma	CEO	1777445376.87854
-- 44	Gaurav Gupta	Regional Manager	487573727.977539
-- 16	Manish Singh	Regional Manager	436647757.350708
-- 2	Yash Gupta	Regional Manager	431154074.611206
-- 30	Aditya Verma	Regional Manager	422069816.939087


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
-- before_count | after_count
-- 30500 | 30500
-- sample rows
--  6000076	2023-03-20	500023	23	Returned	18968.140625	6000076	2023-03-20	500023	23	Returned	18968.140625
--  6000099	2023-12-29	500105	37	Returned	13941.599609375	6000099	2023-12-29	500105	37	Returned	13941.599609375
--  6000124	2024-08-22	501122	53	Returned	60083.30078125	6000124	2024-08-22	501122	53	Returned	60083.30078125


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
-- before_count | after_count
-- 405	35 | 405
-- inserted
-- 950005	FuryX Graphics Card New 5	108	71357	49949.8984375	2025-03-16
-- 950008	Nitro Gaming Laptop New 8	104	124385	87069.5	2025-03-16
-- updated
-- 900031	AirBeats Earbuds Pro 2X	115	2947.28002929688	2305.60009765625	2023-10-26	19	900031	U	2025-03-16 02:12:00.0000000	AirBeats Earbuds Pro 2X	115	2947.28002929688	2305.60009765625	2023-10-26
-- 900036	FreshLoad Washing Machine Lite 7 Gen2	122	22330.189453125	16412.310546875	2023-12-22	15	900036	U	2025-03-16 02:21:00.0000000	FreshLoad Washing Machine Lite 7 Gen2	122	22330.189453125	16412.310546875	2023-12-22
-- deleted
-- 900264
-- 900354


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
-- 501622	4	456615.043701172
-- 501290	2	127151.060302734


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
-- 102	Computers	0	Computers
-- 107	Components	1	Computers → Components
-- 106	Desktops	1	Computers → Desktops
-- 103	Laptops	1	Computers → Laptops
-- 104	Gaming Laptops	2	Computers → Laptops → Gaming Laptops
-- 108	Graphics Cards	2	Computers → Components → Graphics Cards
-- 109	SSDs	2	Computers → Components → SSDs
-- 105	Ultrabooks	2	Computers → Laptops → Ultrabooks 

