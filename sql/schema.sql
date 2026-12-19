-- =====================================================================
-- SECOND-BRAIN-BOTS — the shared Postgres brain
-- Paste this whole file into the Neon SQL Editor and press Run. Once.
-- Safe to re-run: every object uses IF NOT EXISTS / CREATE OR REPLACE.
--
-- Privacy rule: never store full card or account numbers.
-- Use a label like 'Visa 4417' or 'Chase checking'.
-- =====================================================================


-- ---------------------------------------------------------------------
-- BOT 1 — SUBSCRIPTION HUNTER
-- Every card transaction from your bank's CSV export.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS transactions (
    id              bigserial PRIMARY KEY,
    txn_date        date          NOT NULL,
    merchant        text          NOT NULL,          -- clean name: 'Netflix', 'Spotify'
    raw_description text,                            -- original bank text
    amount          numeric(12,2) NOT NULL,          -- positive = money out
    currency        char(3)       NOT NULL DEFAULT 'USD',
    category        text,
    account_label   text,                            -- 'Visa 4417', never a full number
    created_at      timestamptz   NOT NULL DEFAULT now(),
    UNIQUE NULLS NOT DISTINCT (txn_date, merchant, amount, account_label)
);
CREATE INDEX IF NOT EXISTS transactions_merchant_date ON transactions (merchant, txn_date);

-- Your own verdict on each subscription. No row = you never reviewed it.
CREATE TABLE IF NOT EXISTS subscription_notes (
    merchant    text PRIMARY KEY,
    status      text NOT NULL CHECK (status IN ('keep', 'cancel', 'cancelled', 'not a subscription')),
    note        text,
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Recurring charges found in the last 13 months.
CREATE OR REPLACE VIEW v_subscriptions AS
WITH charges AS (
    SELECT merchant, txn_date, amount,
           txn_date - lag(txn_date) OVER (PARTITION BY merchant ORDER BY txn_date) AS gap_days
    FROM transactions
    WHERE amount > 0
      AND txn_date >= current_date - interval '13 months'
),
stats AS (
    SELECT merchant,
           count(*)                                              AS charges,
           min(txn_date)                                         AS first_seen,
           max(txn_date)                                         AS last_seen,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY gap_days) AS median_gap_days,
           (array_agg(amount ORDER BY txn_date ASC))[1]          AS first_amount,
           (array_agg(amount ORDER BY txn_date DESC))[1]         AS last_amount,
           sum(amount)                                           AS total_paid
    FROM charges
    GROUP BY merchant
),
typed AS (
    SELECT *,
           CASE
               WHEN median_gap_days BETWEEN 6   AND 8   AND charges >= 4 THEN 'weekly'
               WHEN median_gap_days BETWEEN 26  AND 35  AND charges >= 3 THEN 'monthly'
               WHEN median_gap_days BETWEEN 85  AND 95  AND charges >= 2 THEN 'quarterly'
               WHEN median_gap_days BETWEEN 355 AND 375 AND charges >= 2 THEN 'yearly'
           END AS cadence
    FROM stats
)
SELECT t.merchant,
       t.cadence,
       t.charges,
       t.first_seen,
       t.last_seen,
       t.first_amount,
       t.last_amount,
       t.total_paid,
       round(t.last_amount * CASE t.cadence WHEN 'weekly' THEN 52 WHEN 'monthly' THEN 12
                                            WHEN 'quarterly' THEN 4 ELSE 1 END, 2) AS yearly_cost,
       (t.last_seen >= current_date - interval '40 days'
        OR t.cadence IN ('quarterly', 'yearly'))                                 AS still_active,
       coalesce(n.status, 'NEVER REVIEWED')                                      AS status,
       n.note
FROM typed t
LEFT JOIN subscription_notes n USING (merchant)
WHERE t.cadence IS NOT NULL
  AND coalesce(n.status, '') <> 'not a subscription'
ORDER BY yearly_cost DESC;

-- Subscriptions that quietly got more expensive.
CREATE OR REPLACE VIEW v_price_hikes AS
SELECT merchant, cadence, first_seen, first_amount, last_amount,
       last_amount - first_amount                                          AS increase,
       round(100 * (last_amount - first_amount) / nullif(first_amount, 0), 1) AS increase_pct,
       round((last_amount - first_amount) *
             CASE cadence WHEN 'weekly' THEN 52 WHEN 'monthly' THEN 12
                          WHEN 'quarterly' THEN 4 ELSE 1 END, 2)           AS extra_per_year
FROM v_subscriptions
WHERE last_amount > first_amount
ORDER BY extra_per_year DESC;


-- ---------------------------------------------------------------------
-- BOT 2 — PRICE TRACKER
-- Items you watch, and every price you log for them.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS watched_items (
    id        bigserial PRIMARY KEY,
    name      text NOT NULL,
    store     text NOT NULL,
    url       text,
    added_on  date NOT NULL DEFAULT current_date,
    UNIQUE (name, store)
);

CREATE TABLE IF NOT EXISTS price_checks (
    id                   bigserial PRIMARY KEY,
    item_id              bigint NOT NULL REFERENCES watched_items (id) ON DELETE CASCADE,
    checked_on           date   NOT NULL DEFAULT current_date,
    price                numeric(12,2) NOT NULL,      -- what you would pay today
    list_price           numeric(12,2),               -- the crossed-out "was" price, if shown
    claimed_discount_pct numeric(5,2),                -- the "40% off" badge, if shown
    UNIQUE (item_id, checked_on)
);

-- Is today's "sale" real? Compares today's price to the last 60 days.
CREATE OR REPLACE VIEW v_price_verdicts AS
WITH latest AS (
    SELECT DISTINCT ON (item_id) *
    FROM price_checks
    ORDER BY item_id, checked_on DESC
),
history AS (
    SELECT l.item_id,
           count(p.id)                                                         AS checks_60d,
           (percentile_cont(0.5) WITHIN GROUP (ORDER BY p.price))::numeric(12,2) AS median_60d,
           min(p.price)                                                        AS low_60d,
           max(p.price)                                                        AS high_60d,
           max(p.price) FILTER (WHERE p.price >= l.list_price)                 AS ever_sold_at_list
    FROM latest l
    JOIN price_checks p
      ON p.item_id = l.item_id
     AND p.checked_on >= l.checked_on - 60
     AND p.checked_on <  l.checked_on
    GROUP BY l.item_id
)
SELECT w.name,
       w.store,
       l.checked_on,
       l.price,
       l.list_price,
       l.claimed_discount_pct,
       h.checks_60d,
       h.median_60d,
       h.low_60d,
       h.high_60d,
       round(100 * (h.median_60d - l.price) / nullif(h.median_60d, 0), 1) AS real_discount_pct,
       CASE
           WHEN coalesce(h.checks_60d, 0) < 5
                THEN 'NOT ENOUGH HISTORY (need 5+ checks)'
           WHEN l.list_price IS NOT NULL AND l.price >= h.median_60d * 0.97
                THEN 'FAKE: the sale price is the normal price'
           WHEN l.list_price IS NOT NULL AND h.ever_sold_at_list IS NULL
                THEN 'SUSPICIOUS: never actually sold at the crossed-out price'
           WHEN l.price <= h.low_60d
                THEN 'REAL: lowest price in 60 days'
           WHEN l.price <  h.median_60d * 0.90
                THEN 'REAL: below the usual price'
           ELSE 'NORMAL PRICE'
       END AS verdict
FROM latest l
JOIN watched_items w ON w.id = l.item_id
LEFT JOIN history h  ON h.item_id = l.item_id
ORDER BY l.checked_on DESC;


-- ---------------------------------------------------------------------
-- BOT 3 — BILL NEGOTIATOR
-- Phone, internet, utility and insurance bills.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bills (
    id             bigserial PRIMARY KEY,
    provider       text          NOT NULL,           -- 'Verizon', 'Comcast'
    service        text          NOT NULL,           -- 'phone', 'internet', 'electric'
    account_label  text,
    bill_date      date          NOT NULL,
    amount         numeric(12,2) NOT NULL,
    plan_name      text,
    line_items     jsonb,                            -- [{"item": "...", "amount": 0.00}]
    UNIQUE (provider, service, bill_date)
);

CREATE TABLE IF NOT EXISTS negotiations (
    id          bigserial PRIMARY KEY,
    provider    text NOT NULL,
    service     text NOT NULL,
    sent_on     date NOT NULL DEFAULT current_date,
    channel     text,                                -- 'chat', 'email', 'phone'
    asked_for   text,
    outcome     text CHECK (outcome IN ('pending', 'won', 'partial', 'refused')),
    new_amount  numeric(12,2),
    notes       text
);

-- Latest bill vs the one before it, and vs the cheapest in the last 12 months.
CREATE OR REPLACE VIEW v_bill_changes AS
WITH ordered AS (
    SELECT b.*,
           lag(amount)    OVER w AS prev_amount,
           lag(bill_date) OVER w AS prev_date,
           row_number()   OVER (PARTITION BY provider, service ORDER BY bill_date DESC) AS rn
    FROM bills b
    WINDOW w AS (PARTITION BY provider, service ORDER BY bill_date)
),
low12 AS (
    SELECT provider, service, min(amount) AS lowest_12m
    FROM bills
    WHERE bill_date >= current_date - interval '12 months'
    GROUP BY provider, service
)
SELECT o.provider,
       o.service,
       o.plan_name,
       o.bill_date,
       o.amount,
       o.prev_date,
       o.prev_amount,
       o.amount - o.prev_amount                                              AS change,
       round(100 * (o.amount - o.prev_amount) / nullif(o.prev_amount, 0), 1) AS change_pct,
       l.lowest_12m,
       round((o.amount - l.lowest_12m) * 12, 2)                              AS extra_per_year_vs_low,
       CASE
           WHEN o.prev_amount IS NULL         THEN 'FIRST BILL ON FILE'
           WHEN o.amount > o.prev_amount      THEN 'WENT UP'
           WHEN o.amount < o.prev_amount      THEN 'WENT DOWN'
           ELSE 'SAME'
       END AS verdict
FROM ordered o
JOIN low12 l USING (provider, service)
WHERE o.rn = 1
ORDER BY change_pct DESC NULLS LAST;


-- ---------------------------------------------------------------------
-- BOT 4 — RECEIPT VAULT
-- Every purchase you might return, repair or claim.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS purchases (
    id                     bigserial PRIMARY KEY,
    item                   text NOT NULL,             -- 'MacBook Air 13 M4'
    store                  text,
    purchase_date          date NOT NULL,
    price                  numeric(12,2),
    order_number           text,
    serial_number          text,
    return_window_days     int,                       -- e.g. 30
    warranty_months        int,                       -- e.g. 12
    extended_warranty_until date,                     -- AppleCare, card benefit, etc.
    receipt_location       text,                      -- 'Gmail: search "order 112-88"'
    notes                  text,
    UNIQUE NULLS NOT DISTINCT (item, purchase_date, order_number)
);

CREATE OR REPLACE VIEW v_deadlines AS
WITH d AS (
    SELECT p.*,
           purchase_date + return_window_days                                    AS return_by,
           coalesce(extended_warranty_until,
                    (purchase_date + make_interval(months => nullif(warranty_months, 0)))::date) AS warranty_until
    FROM purchases p
)
SELECT item, store, purchase_date, price, order_number, serial_number,
       return_by,
       return_by - current_date       AS days_to_return,
       warranty_until,
       warranty_until - current_date  AS days_of_warranty_left,
       CASE
           WHEN return_by >= current_date AND return_by - current_date <= 7 THEN 'RETURN WINDOW CLOSES THIS WEEK'
           WHEN return_by >= current_date                                  THEN 'CAN STILL RETURN'
           WHEN warranty_until >= current_date
                AND warranty_until - current_date <= 30                    THEN 'WARRANTY ENDS THIS MONTH'
           WHEN warranty_until >= current_date                             THEN 'UNDER WARRANTY'
           ELSE 'EXPIRED'
       END AS status,
       receipt_location,
       notes
FROM d
ORDER BY least(
    CASE WHEN return_by      >= current_date THEN return_by      END,
    CASE WHEN warranty_until >= current_date THEN warranty_until END
) NULLS LAST;


-- ---------------------------------------------------------------------
-- BOT 5 — BRAIN ROUTER
-- Free-form facts you want the brain to remember,
-- plus a log of every question you asked it.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS memory (
    id          bigserial PRIMARY KEY,
    topic       text NOT NULL,                        -- 'insurance', 'car', 'promo codes'
    fact        text NOT NULL,
    remind_on   date,
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (topic, fact)
);

CREATE TABLE IF NOT EXISTS questions_log (
    id          bigserial PRIMARY KEY,
    asked_at    timestamptz NOT NULL DEFAULT now(),
    question    text NOT NULL,
    sql_used    text,
    answer      text
);

-- One screen with everything that needs your attention.
CREATE OR REPLACE VIEW v_money_leaks AS
SELECT 'forgotten subscription' AS leak, merchant AS what,
       yearly_cost AS usd,
       '$' || yearly_cost || ' per year, ' || cadence || ', last charged ' || last_seen AS detail
FROM v_subscriptions
WHERE status = 'NEVER REVIEWED' AND still_active
UNION ALL
SELECT 'subscription price hike', merchant, extra_per_year,
       first_amount || ' -> ' || last_amount || ' (+' || increase_pct || '%), $' || extra_per_year || ' extra per year'
FROM v_price_hikes
UNION ALL
SELECT 'bill went up', provider || ' ' || service, extra_per_year_vs_low,
       prev_amount || ' -> ' || amount || ' (+' || change_pct || '%), $' || extra_per_year_vs_low || ' per year above your lowest bill'
FROM v_bill_changes
WHERE verdict = 'WENT UP'
UNION ALL
SELECT 'deadline', item, price,
       status || ', item cost $' || coalesce(price::text, '?') || ' (return by ' || coalesce(return_by::text, '-') ||
       ', warranty until ' || coalesce(warranty_until::text, '-') || ')'
FROM v_deadlines
WHERE status IN ('RETURN WINDOW CLOSES THIS WEEK', 'WARRANTY ENDS THIS MONTH')
UNION ALL
SELECT 'reminder', topic, NULL, fact
FROM memory
WHERE remind_on BETWEEN current_date AND current_date + 7
ORDER BY usd DESC NULLS LAST;
