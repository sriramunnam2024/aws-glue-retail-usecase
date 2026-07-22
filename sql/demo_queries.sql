-- Demo queries for recruiters / portfolio walkthrough
-- Run in Athena (engine v3, workgroup with scan limits recommended)

-- 1. Silver layer health check
SELECT
    COUNT(*) AS total_events,
    COUNT(DISTINCT customer_id) AS unique_customers,
    COUNT(DISTINCT country) AS countries,
    MIN(event_date) AS earliest_date,
    MAX(event_date) AS latest_date
FROM retail_lakehouse.events;

-- 2. Daily revenue by country (gold)
SELECT
    event_date,
    country,
    ROUND(revenue, 2) AS revenue,
    units_sold,
    order_count
FROM retail_lakehouse.daily_revenue
ORDER BY event_date DESC, revenue DESC
LIMIT 20;

-- 3. Top 10 products by revenue
SELECT
    stock_code,
    description,
    ROUND(revenue, 2) AS revenue,
    units_sold
FROM retail_lakehouse.top_products
LIMIT 10;

-- 4. Revenue share by country (silver, ad-hoc)
SELECT
    country,
    ROUND(SUM(line_total), 2) AS revenue,
    ROUND(100.0 * SUM(line_total) / SUM(SUM(line_total)) OVER (), 2) AS pct_of_total
FROM retail_lakehouse.events
GROUP BY country
ORDER BY revenue DESC
LIMIT 15;

-- 5. Recent high-value line items
SELECT
    invoice_no,
    stock_code,
    description,
    quantity,
    unit_price,
    line_total,
    country,
    event_date
FROM retail_lakehouse.events
WHERE line_total > 500
ORDER BY line_total DESC
LIMIT 10;
