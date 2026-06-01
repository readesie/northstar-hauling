-- =============================================================================
-- NORTH STAR HAULING CO. — Core Analytical Queries
-- =============================================================================

-- ─── 1. JOB MARGIN BY CUSTOMER ───────────────────────────────────────────────
-- Gross margin per job, rolled up by customer. Drives customer scorecard.

SELECT
    c.customer_name,
    c.customer_type,
    j.job_type,
    j.material_type,
    COUNT(DISTINCT j.job_id)                        AS jobs_count,
    SUM(l.tons)                                     AS total_tons,
    SUM(l.tons * j.contracted_rate)                 AS gross_revenue,
    SUM(f.fuel_cost_allocated)                      AS total_fuel_cost,
    SUM(l.tons * j.contracted_rate)
      - SUM(f.fuel_cost_allocated)                  AS gross_margin,
    ROUND(
      (SUM(l.tons * j.contracted_rate)
        - SUM(f.fuel_cost_allocated))
      / NULLIF(SUM(l.tons * j.contracted_rate), 0) * 100, 1
    )                                               AS margin_pct,
    AVG(DATEDIFF(day, j.invoice_date,
        GETDATE()))                                 AS avg_days_to_payment
FROM dbo.jobs j
INNER JOIN dbo.customers c  ON j.customer_id = c.customer_id
INNER JOIN dbo.loads l      ON j.job_id = l.job_id
LEFT JOIN (
    -- Allocate fuel cost to jobs by pro-rating truck-day fuel spend
    SELECT
        l2.job_id,
        l2.truck_id,
        CAST(l2.load_dttm AS DATE)          AS load_date,
        SUM(f2.total_cost)
          / NULLIF(COUNT(DISTINCT l2.job_id), 0) AS fuel_cost_allocated
    FROM dbo.loads l2
    INNER JOIN dbo.stg_fuel_txn f2
      ON l2.truck_id = f2.truck_id
     AND CAST(l2.load_dttm AS DATE) = f2.fill_date
    GROUP BY l2.job_id, l2.truck_id, CAST(l2.load_dttm AS DATE)
) f ON j.job_id = f.job_id
WHERE j.status IN ('COMPLETE','IN_PROGRESS')
GROUP BY c.customer_name, c.customer_type, j.job_type, j.material_type
ORDER BY gross_margin DESC;
GO


-- ─── 2. FUEL COST PER MILE BY TRUCK (ROLLING 90 DAYS) ────────────────────────

SELECT
    t.truck_id,
    t.truck_number,
    t.year,
    t.make,
    t.model,
    SUM(f.gallons)                          AS total_gallons,
    SUM(f.total_cost)                       AS total_fuel_cost,
    SUM(tel.miles_driven)                   AS total_miles,
    ROUND(SUM(f.total_cost)
      / NULLIF(SUM(tel.miles_driven), 0), 4) AS cost_per_mile,
    ROUND(SUM(tel.miles_driven)
      / NULLIF(SUM(f.gallons), 0), 2)       AS mpg,
    SUM(tel.idle_minutes)                   AS total_idle_min,
    ROUND(SUM(tel.idle_minutes)
      / NULLIF(SUM(tel.engine_hours)*60, 0) * 100, 1) AS idle_pct
FROM dbo.trucks t
INNER JOIN dbo.stg_fuel_txn f
  ON t.truck_id = f.truck_id
 AND f.fill_date >= DATEADD(day, -90, GETDATE())
INNER JOIN dbo.stg_telematics tel
  ON t.truck_id = tel.truck_id
 AND tel.trip_date >= DATEADD(day, -90, GETDATE())
WHERE t.status = 'ACTIVE'
GROUP BY t.truck_id, t.truck_number, t.year, t.make, t.model
ORDER BY cost_per_mile;
GO


-- ─── 3. TRUCK UTILIZATION BY MONTH ───────────────────────────────────────────
-- How many revenue-generating days did each truck operate?

WITH calendar AS (
    SELECT CAST(DATEADD(month, number, '2024-01-01') AS DATE) AS month_start
    FROM master..spt_values
    WHERE type = 'P' AND number BETWEEN 0 AND 23
),
truck_days AS (
    SELECT
        t.truck_id,
        t.truck_number,
        DATEFROMPARTS(YEAR(l.load_dttm), MONTH(l.load_dttm), 1) AS month_start,
        COUNT(DISTINCT CAST(l.load_dttm AS DATE))   AS revenue_days,
        SUM(l.tons)                                  AS tons_hauled,
        COUNT(*)                                     AS total_loads
    FROM dbo.loads l
    INNER JOIN dbo.trucks t ON l.truck_id = t.truck_id
    GROUP BY t.truck_id, t.truck_number,
             DATEFROMPARTS(YEAR(l.load_dttm), MONTH(l.load_dttm), 1)
)
SELECT
    td.truck_number,
    FORMAT(td.month_start, 'yyyy-MM')               AS month,
    td.revenue_days,
    -- Approximate available working days (weekdays in month)
    (DATEDIFF(day, td.month_start,
              EOMONTH(td.month_start)) + 1
     - 2 * DATEDIFF(week, td.month_start,
                    EOMONTH(td.month_start)))        AS approx_working_days,
    ROUND(td.revenue_days * 100.0
      / NULLIF(
          DATEDIFF(day, td.month_start, EOMONTH(td.month_start)) + 1
          - 2 * DATEDIFF(week, td.month_start, EOMONTH(td.month_start)),
          0), 1)                                     AS utilization_pct,
    td.tons_hauled,
    td.total_loads,
    ROUND(td.tons_hauled / NULLIF(td.revenue_days, 0), 2) AS tons_per_day
FROM truck_days td
ORDER BY td.truck_number, td.month_start;
GO


-- ─── 4. MAINTENANCE LOOKAHEAD (NEXT 30 DAYS) ─────────────────────────────────
-- Flags trucks approaching service milestones based on current odometer
-- and average daily miles from telematics.

WITH daily_miles AS (
    SELECT
        truck_id,
        AVG(miles_driven) AS avg_miles_per_day
    FROM dbo.stg_telematics
    WHERE trip_date >= DATEADD(day, -30, GETDATE())
    GROUP BY truck_id
)
SELECT
    t.truck_number,
    t.current_odometer,
    ROUND(dm.avg_miles_per_day, 0)          AS avg_daily_miles,
    -- Oil change every 15,000 miles
    15000 - (t.current_odometer % 15000)    AS miles_to_oil_change,
    ROUND((15000 - (t.current_odometer % 15000))
      / NULLIF(dm.avg_miles_per_day, 0), 0) AS days_to_oil_change,
    -- Annual DOT inspection (simplified: flag if > 330 days since last)
    DATEDIFF(day, t.last_dot_inspection, GETDATE()) AS days_since_dot_insp,
    CASE
        WHEN DATEDIFF(day, t.last_dot_inspection, GETDATE()) > 330
        THEN 'SCHEDULE NOW'
        WHEN DATEDIFF(day, t.last_dot_inspection, GETDATE()) > 300
        THEN 'UPCOMING'
        ELSE 'OK'
    END                                     AS dot_inspection_status
FROM dbo.trucks t
LEFT JOIN daily_miles dm ON t.truck_id = dm.truck_id
WHERE t.status = 'ACTIVE'
ORDER BY days_to_oil_change;
GO
