-- =====================================================================
-- DEMO DATA — optional. Run after schema.sql to see every view work
-- before you load your own numbers. Remove it with sql/reset_demo.sql.
-- All dates are relative to today, so the demo never goes stale.
-- =====================================================================

-- 12 months of a streaming sub that went from 9.99 to 13.99
INSERT INTO transactions (txn_date, merchant, amount, account_label, category)
SELECT current_date - (n * 30), 'StreamFlix',
       CASE WHEN n > 5 THEN 9.99 ELSE 13.99 END, 'Demo Visa 0000', 'subscriptions'
FROM generate_series(0, 11) AS n
ON CONFLICT DO NOTHING;

-- A cloud storage plan nobody remembers
INSERT INTO transactions (txn_date, merchant, amount, account_label, category)
SELECT current_date - 3 - (n * 30), 'CloudBox Storage', 2.99, 'Demo Visa 0000', 'subscriptions'
FROM generate_series(0, 11) AS n
ON CONFLICT DO NOTHING;

-- A yearly renewal
INSERT INTO transactions (txn_date, merchant, amount, account_label, category) VALUES
    (current_date - 360, 'VPN Pro', 59.99, 'Demo Visa 0000', 'subscriptions'),
    (current_date - 2,   'VPN Pro', 71.88, 'Demo Visa 0000', 'subscriptions')
ON CONFLICT DO NOTHING;

-- Normal one-off spending (should NOT show up as a subscription)
INSERT INTO transactions (txn_date, merchant, amount, account_label, category) VALUES
    (current_date - 10, 'Corner Grocery', 64.20, 'Demo Visa 0000', 'groceries'),
    (current_date - 45, 'Corner Grocery', 38.75, 'Demo Visa 0000', 'groceries'),
    (current_date - 50, 'Gas Station',    41.00, 'Demo Visa 0000', 'transport')
ON CONFLICT DO NOTHING;

-- Headphones: "40% off" today, but that has been the price for 60 days
INSERT INTO watched_items (name, store) VALUES ('Demo Headphones X2', 'DemoMart')
ON CONFLICT DO NOTHING;
INSERT INTO price_checks (item_id, checked_on, price, list_price, claimed_discount_pct)
SELECT (SELECT id FROM watched_items WHERE name = 'Demo Headphones X2'),
       current_date - (n * 7), 179.99,
       CASE WHEN n = 0 THEN 299.99 END,
       CASE WHEN n = 0 THEN 40 END
FROM generate_series(0, 8) AS n
ON CONFLICT DO NOTHING;

-- Internet bill: +5% this month
INSERT INTO bills (provider, service, bill_date, amount, plan_name)
SELECT 'Demo Internet Co', 'internet', current_date - (n * 30),
       CASE WHEN n = 0 THEN 83.99 ELSE 79.99 END, '500 Mbps'
FROM generate_series(0, 5) AS n
ON CONFLICT DO NOTHING;

-- A laptop with a warranty ending soon, and a jacket still returnable
INSERT INTO purchases (item, store, purchase_date, price, order_number, return_window_days, warranty_months, receipt_location) VALUES
    ('Demo Laptop 14', 'DemoMart', (current_date - interval '12 months')::date + 20, 1099.00, 'DEMO-1001', 30, 12, 'Gmail: search "DEMO-1001"'),
    ('Demo Rain Jacket', 'DemoOutdoor', current_date - 25, 129.00, 'DEMO-2002', 30, 0, 'Photo in Camera Roll')
ON CONFLICT DO NOTHING;

INSERT INTO memory (topic, fact, remind_on) VALUES
    ('car insurance', 'Policy renews soon. Get 2 quotes before renewing.', current_date + 5)
ON CONFLICT DO NOTHING;
