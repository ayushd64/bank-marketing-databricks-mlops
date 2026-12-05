# Model Card — Bank Subscription Classifier

## 1. Model identity

| Field | Value |
|---|---|
| Registry name | `bank_marketing_ml.ml.bank_subscription_classifier` |
| Verified alias / version | `Champion` → **v2** in the audited workspace |
| Estimator | `HistGradientBoostingClassifier` with a persisted scikit-learn preprocessing pipeline |
| Output | Two probabilities, corresponding to classes `[0, 1]` |
| Default interpretation | Class 1 = historical term-deposit subscription (`y=yes`) |
| Operating threshold used in project | **0.10** (for binary classification) |
| Separate prioritization rule | Highest-ranked **10%** of each batch |
| Environment (audit snapshot) | Python 3.12.3; scikit-learn 1.7.2; MLflow 3.12.0; PySpark 4.2.0 |
| Development status | Educational historical proof-of-concept; **not approved for real financial decisions** |

The model was trained and selected in the repository's `05_training/05_model_training.ipynb`, registered/evaluated in `06_registry/06_model_registry_and_evaluation.ipynb`, and verified in `10_final_audit/10_project_audit.ipynb`.

## 2. Intended use and exclusions

**Intended:** Demonstrate ranking of historical bank campaign-contact observations based on attributes available before a current marketing call; help learn Databricks MLOps architecture, model evaluation, and budget-constrained prioritization.

**Not intended:** Creditworthiness, lending, eligibility, automatic customer denial, causal uplift estimation, ROI optimization, or live targeting without additional validation and compliance review. The score is an estimated probability **conditional on this historical dataset**, not the incremental value caused by an outbound call.

## 3. Dataset and target

- Source: UCI Machine Learning Repository, **Bank Marketing** (`bank-full.csv` variant), https://archive.ics.uci.edu/dataset/222/bank+marketing .
- 45,211 historic campaign-contact rows; **5,289 positive** (`y=yes`), **39,922 negative**, prevalence **11.70%**.
- Target `label=1` for yes and `0` for no.
- Data is historical, from a Portuguese bank's direct-marketing contacts; it is not a current distribution of real customers.
- Each row is a historical contact observation; **unique customer identities are not provided**. Multiple contact observations may relate to the same person.
- Stratified random seed-42 split: **31,647 training**, **6,782 validation**, **6,782 held-out test**.

Random record-level splits are convenient for learning but do not guarantee independence of customers across partitions or simulate a later marketing campaign. The held-out set was used for final evaluation only, after selecting model/hyperparameters/decision threshold on training and validation.

## 4. Predictors and preprocessing

### Included model inputs (14)

| Type | Inputs |
|---|---|
| Numeric (6) | `age`, `balance`, `previous`, `balance_signed_log`, `has_negative_balance`, `had_previous_contact` |
| Categorical (8) | `job`, `marital`, `education`, `default`, `housing`, `loan`, `poutcome`, `age_band` |

The four engineered columns are `age_band`, signed log of `balance`, negative balance indicator and previous contact indicator. All 14 are included in the final estimator. Training-only exploratory Mutual Information was performed, but the final model **did not** implement a separately selected reduced feature subset.

The full model pipeline applies median imputation and standardization to numeric features and most-frequent imputation plus one-hot encoding (`handle_unknown='ignore'`) to categorical features. The training matrix expanded to **40 encoded columns**. Preprocessing is nested inside each cross-validation estimator to avoid fitting encoders/scalers on validation folds.

### Excluded current-campaign or target-derived variables

- `duration` (current call duration), `contact`, `day`, `month`, `campaign`; `pdays` was excluded due to the defined pre-contact availability assumption.
- `y`, `label`, and `record_id` are **not model predictors**.
- Caveat: `record_id` is a SHA-256 hash of **all 17 original historical CSV fields**, including `duration` and `y`, constructed solely to reconcile historical rows. It must **not** serve as a production identifier for new pre-contact records.

## 5. Training and selection

Three classifiers were evaluated using 3-fold stratified cross-validation on the training partition. **Average Precision** (a summary of the precision-recall curve) was the primary selection metric, appropriate for a low-positive-rate dataset.

| Model | CV Average Precision | CV ROC-AUC | CV F1 (default threshold) |
|---|---:|---:|---:|
| Histogram Gradient Boosting | **0.3674** | 0.7244 | 0.2709 |
| Logistic Regression | 0.3567 | **0.7269** | 0.3405 |
| Random Forest | 0.3534 | 0.7148 | **0.3800** |

Selected algorithm: `HistGradientBoostingClassifier`. A limited `RandomizedSearchCV` (3 tested configurations) selected **`learning_rate=0.03`, `max_leaf_nodes=15`** with training CV Average Precision **0.3687** (baseline **0.3674**). Other initial settings, including `max_iter=100`, follow the model construction notebook.

The validation split was used to choose **threshold 0.10** based on best F2 among a fixed 0.05–0.95 grid. The threshold is a **decision rule applied after probability prediction**, not a training parameter or a built-in serving endpoint cutoff.

## 6. Evaluation results

### Ranking metrics

| Metric | Validation | Held-out test |
|---|---:|---:|
| Average Precision (PR-AUC summary) | 0.3737 | **0.3887** |
| ROC-AUC | 0.7387 | **0.7309** |
| Precision among highest-ranked 10% | 43.74% | **43.15%** |
| Top-10% lift versus baseline | 3.74× | **3.69×** |

On test data, the highest-ranked **679 / 6,782** observations contained **293** of the **793** recorded subscribers (precision 293/679 = 43.15%). Test prevalence was ~11.69%. This is *historical ranking lift*, **not causal contact uplift**, business profit, or an experimental estimate of campaign effectiveness.

### Test classification at threshold 0.10

| Metric | Test value |
|---|---:|
| Precision, class 1 | **0.2282** |
| Recall, class 1 | **0.6116** |
| F1, class 1 | **0.3324** |
| True negatives | 4,349 |
| False positives | 1,640 |
| False negatives | 308 |
| True positives | 485 |

The default-0.50 validation report from the training notebook reported higher precision and much lower recall. Do not compare its precision/F1 directly to the test's 0.10 classification threshold without recomputing validation metrics at 0.10.

**Calibration has not been formally assessed.** Numerical scores should not be treated as calibrated financial forecasts or recommendations.

## 7. Registration, signature and inference

- MLflow tracked the selected estimator and its fitted preprocessing operations.
- The initial registered model **v1** described a long-integer output but the configured PyFunc mode returned probabilities. **v2** fixed the model signature to `Tensor('float64', (-1, 2))` while preserving the same trained estimator. It did **not** improve or retrain the model.
- Unity Catalog `Champion` alias points to v2 in the audited workspace. Changing the alias alone does not update an already deployed serving endpoint.
- Local native estimator probabilities, MLflow PyFunc probabilities and persisted historical scoring probabilities were compared successfully in the final audit.
- Online Model Serving was tested with a `dataframe_records` request and matched local probabilities for the submitted example.

## 8. Monitoring and test coverage

The six-task Job scores a fixed historical test cohort, validates predictions, and monitors the same Job run's outputs. Its last audited snapshot recorded **6,782** predictions, **679** top-decile flags, and **7/7 PASS** quality/drift checks.

Monitoring covers duplicate IDs, invalid probabilities, correct priority count, PSI for `age` and signed-log `balance`, and TVD for `job` and `housing`. The baseline/current comparison is across randomly split historical samples, **not true forward-time production drift**. The educational PSI/TVD thresholds are 0.20/0.10.

## 9. Risks, limitations and governance

- **Time and grouping:** Random row splits may overstate prospective generalization. A real banking system should use time-aware and customer-group-aware validation, with data measured at a defined pre-contact timestamp.
- **Availability and leakage:** Some historical fields may not be available at the prediction instant. The hash-based record ID incorporates outcome data and must be replaced with a source-issued, outcome-independent event/customer key.
- **Bias and fairness:** `age`, `job`, education, marital status, housing and loan status may raise fairness, privacy and regulatory concerns. No demographic fairness audit, subgroup calibration study, or compliance approval was completed.
- **Economic validity:** The dataset does not include the costs/revenues and counterfactual experiment needed to choose an optimal profit-maximizing policy or quantify causal benefits of outreach.
- **Shift and operating conditions:** Old geographic and market context, class imbalance, missing customer IDs, absent live labels, potential model miscalibration and untested failure modes limit operational applicability.
- **Scope:** No automatic retraining, model promotion gates, CI/CD, service-level guarantees or independent live operational validation.

**Approval statement:** `Champion` is an alias assigned for this learning project, not a production banking approval.

## 10. References

- UCI Bank Marketing dataset: https://archive.ics.uci.edu/dataset/222/bank+marketing
- Source notebooks in this repository: `04_features/`, `05_training/`, `06_registry/`, `07_inference/`, `10_final_audit/`
- Operational context: [architecture.md](architecture.md), [runbook.md](runbook.md)
