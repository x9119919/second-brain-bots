-- Removes the demo rows from demo_data.sql. Your own data is untouched.
DELETE FROM transactions  WHERE account_label = 'Demo Visa 0000';
DELETE FROM watched_items WHERE store = 'DemoMart';
DELETE FROM bills         WHERE provider = 'Demo Internet Co';
DELETE FROM purchases     WHERE order_number LIKE 'DEMO-%';
DELETE FROM memory        WHERE fact = 'Policy renews soon. Get 2 quotes before renewing.';
