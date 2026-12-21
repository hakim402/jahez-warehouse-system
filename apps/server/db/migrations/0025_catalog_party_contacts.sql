ALTER TABLE parties
  ADD COLUMN email varchar(254),
  DROP CONSTRAINT parties_customer_whatsapp_check,
  ADD CONSTRAINT parties_whatsapp_check CHECK (
    default_whatsapp_number IS NULL OR default_whatsapp_number ~ '^[+][1-9][0-9]{6,14}$'
  );
