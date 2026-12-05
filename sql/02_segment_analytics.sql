
-- Bank Marketing: Historical segment analytics
-- These are descriptive associations, not causal effects.

-- 1. Subscription rate by occupation
SELECT
    category AS job,
    total_records,
    subscribed_records,
    subscription_rate_pct
FROM bank_marketing_ml.gold.segment_subscription_summary
WHERE segment = 'job'
ORDER BY subscription_rate_pct DESC;


-- 2. Subscription rate by age group
SELECT
    age_group,
    total_records,
    subscribed_records,
    subscription_rate_pct
FROM bank_marketing_ml.gold.age_group_summary
ORDER BY age_group;


-- 3. Subscription rate by contact attempts
SELECT
    contact_attempt_group,
    total_records,
    subscribed_records,
    subscription_rate_pct
FROM bank_marketing_ml.gold.campaign_attempt_summary
ORDER BY
    CASE contact_attempt_group
        WHEN '1' THEN 1
        WHEN '2-3' THEN 2
        WHEN '4-6' THEN 3
        WHEN '7+' THEN 4
    END;
