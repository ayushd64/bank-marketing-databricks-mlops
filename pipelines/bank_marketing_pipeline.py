
from pyspark import pipelines as dp
from pyspark.sql import functions as F

SOURCE_TABLE = "bank_marketing_ml.bronze.campaign_raw"

NUMERIC_COLS = [
    "age", "balance", "day", "duration",
    "campaign", "pdays", "previous"
]

CATEGORICAL_COLS = [
    "job", "marital", "education", "default",
    "housing", "loan", "contact", "month",
    "poutcome", "y"
]

# These rules stop the update if invalid data is detected.
QUALITY_RULES = {
    "valid_age": "age BETWEEN 18 AND 110",
    "valid_day": "day BETWEEN 1 AND 31",
    "valid_duration": "duration >= 0",
    "valid_campaign": "campaign >= 1",
    "valid_pdays": "pdays >= -1",
    "valid_previous": "previous >= 0",
    "valid_target": "y IN ('yes', 'no')",
    "valid_label": "label IN (0, 1)",
    "metadata_present": (
        "source_file IS NOT NULL "
        "AND ingested_at IS NOT NULL"
    )
}


# -------------------------------------------
# SILVER: Clean and validate source data
# -------------------------------------------

@dp.materialized_view(
    name="campaign_clean_managed",
    comment="Validated bank marketing campaign records"
)
@dp.expect_all_or_fail(QUALITY_RULES)
@dp.expect(
    "education_available",
    "education <> 'unknown'"
)
def campaign_clean_managed():

    df = spark.read.table(SOURCE_TABLE)

    for column in CATEGORICAL_COLS:
        df = df.withColumn(
            column,
            F.lower(F.trim(F.col(column)))
        )

    for column in NUMERIC_COLS:
        df = df.withColumn(
            column,
            F.expr(
                f"try_cast(`{column}` AS INT)"
            )
        )

    df = df.withColumn(
        "label",
        F.when(F.col("y") == "yes", F.lit(1))
         .when(F.col("y") == "no", F.lit(0))
         .otherwise(F.lit(None).cast("int"))
    )

    return df


# -------------------------------------------
# GOLD: Subscription statistics by job
# -------------------------------------------

@dp.materialized_view(
    name="job_subscription_summary_managed",
    comment="Subscription statistics by occupation"
)
def job_subscription_summary_managed():

    df = spark.read.table("campaign_clean_managed")

    return (
        df.groupBy("job")
        .agg(
            F.count("*").alias("total_records"),
            F.sum("label").alias("subscribed_records")
        )
        .withColumn(
            "subscription_rate_pct",
            F.round(
                F.col("subscribed_records") * 100.0 /
                F.col("total_records"),
                2
            )
        )
    )
