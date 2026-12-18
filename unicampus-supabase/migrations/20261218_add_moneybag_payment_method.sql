-- Add 'Moneybag' to public.payments.payment_method check constraint
BEGIN;

ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_payment_method_check;

ALTER TABLE public.payments
  ADD CONSTRAINT payments_payment_method_check CHECK (
    payment_method IN ('bKash', 'SSLCommerz', 'Moneybag', 'Nagad', 'Bank Transfer', 'Card')
  );

COMMIT;
