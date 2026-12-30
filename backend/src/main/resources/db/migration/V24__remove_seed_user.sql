-- Removes the 'user' account seeded by V3. Its password was committed in plain text to
-- V3__seed_data.java and is therefore public in this repository's history, so the account is a
-- standing credential leak wherever the migration has run. V16 removed V3's 'admin' for the same
-- reason; this is its counterpart for the second seeded account.
--
-- The order and the treatment of dependent rows follow V16: every reference to app_user(id) is
-- ON DELETE RESTRICT, so the references are cleared first, and an invoice keeps its row with
-- closed_by nulled because it is business data, not the account's data.
--
-- On a database where the account was already removed by hand every statement matches no row.

UPDATE invoice SET closed_by = NULL WHERE closed_by = (SELECT id FROM app_user WHERE username = 'user');

DELETE FROM product_change_log WHERE user_id = (SELECT id FROM app_user WHERE username = 'user');

DELETE FROM stock_movement WHERE user_id = (SELECT id FROM app_user WHERE username = 'user');

DELETE FROM app_user WHERE username = 'user';
