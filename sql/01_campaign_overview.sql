
-- Bank Marketing: Overall campaign statistics
-- Source: Cleaned Silver Delta table

SELECT
    COUNT(*) AS total_records,
    SUM(label) AS total_subscriptions,
    COUNT(*) - SUM(label) AS non_subscriptions,
    ROUND(100.0 * AVG(label), 2)
        AS subscription_rate_pct
FROM bank_marketing_ml.silver.campaign_clean;
