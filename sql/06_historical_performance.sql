
-- Bank Marketing: Retrospective ranking performance
-- Historical simulation only.
-- Requires known labels from the held-out test data.

WITH latest_run AS (
    SELECT job_run_id
    FROM bank_marketing_ml.gold.job_scoring_audit
    WHERE status = 'PASSED'
      AND job_run_id RLIKE '^[0-9]+$'
    ORDER BY checked_at DESC
    LIMIT 1
),

performance AS (
    SELECT
        COUNT(*) AS evaluated_records,

        SUM(
            CASE WHEN p.top_10pct_priority
                 THEN 1 ELSE 0 END
        ) AS priority_records,

        SUM(
            CASE
                WHEN p.top_10pct_priority
                     AND l.label = 1
                THEN 1 ELSE 0
            END
        ) AS subscribers_in_priority_group,

        AVG(CAST(l.label AS DOUBLE)) AS baseline_rate,

        AVG(
            CASE WHEN p.top_10pct_priority
                 THEN CAST(l.label AS DOUBLE)
            END
        ) AS precision_at_top_10pct

    FROM bank_marketing_ml.gold.campaign_job_predictions p

    JOIN latest_run r
        ON p.job_run_id = r.job_run_id

    JOIN bank_marketing_ml.gold.campaign_labels l
        ON p.record_id = l.record_id
)

SELECT
    evaluated_records,
    priority_records,
    subscribers_in_priority_group,
    ROUND(baseline_rate, 4) AS baseline_rate,
    ROUND(precision_at_top_10pct, 4)
        AS precision_at_top_10pct,
    ROUND(
        precision_at_top_10pct /
        NULLIF(baseline_rate, 0),
        2
    ) AS lift_at_top_10pct
FROM performance;
