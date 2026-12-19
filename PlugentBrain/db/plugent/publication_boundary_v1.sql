-- Only the isolated publisher can consume an Owner request. The version lock
-- serializes the snapshot with all seven source triggers, including imports.
CREATE OR REPLACE FUNCTION plugent.consume_publication() RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  job plugent.publication_requests%ROWTYPE;
  tenant bigint;
BEGIN
  SELECT * INTO job FROM plugent.publication_requests ORDER BY requested_at LIMIT 1 FOR UPDATE SKIP LOCKED;
  IF NOT FOUND THEN RETURN false; END IF;
  tenant := job.account_id;
  DELETE FROM plugent.publication_requests WHERE account_id = tenant;
  PERFORM 1 FROM public.accounts a JOIN public.account_users m ON m.account_id = a.id
    WHERE a.id = tenant AND a.status = 0 AND coalesce(a.custom_attributes->>'marked_for_deletion_at','') = ''
    AND m.user_id = job.actor_id AND m.role = 1 FOR SHARE;
  IF NOT FOUND OR job.requested_at < now() - interval '5 minutes' THEN RETURN false; END IF;
  PERFORM set_config('plugent.account_id', tenant::text, true);
  PERFORM set_config('plugent.actor_id', job.actor_id::text, true);
  PERFORM pg_advisory_xact_lock(hashtextextended('plugent.publication/' || tenant, 0));
  PERFORM 1 FROM plugent.publication_versions
    WHERE account_id = tenant AND version = job.expected AND published_version < version FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  -- COPY_REVIEWED
  UPDATE plugent.publication_versions SET version = version + 1, published_version = version + 1,
    updated_at = now() WHERE account_id = tenant;
  RETURN true;
END $$;
REVOKE ALL ON FUNCTION plugent.consume_publication() FROM PUBLIC;

-- Privacy withdrawals are destructive to the snapshot. Making a source
-- visible again cannot restore a previously withdrawn value.
CREATE OR REPLACE FUNCTION plugent.bump_publication_version() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  tenant bigint := coalesce(NEW.account_id, OLD.account_id);
  row_data jsonb := to_jsonb(NEW);
  prior jsonb := to_jsonb(OLD);
BEGIN
  IF TG_OP = 'UPDATE' AND (NEW.account_id <> OLD.account_id OR NEW.id <> OLD.id) THEN
    RAISE EXCEPTION 'immutable source identity';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('plugent.publication/' || tenant, 0));
  INSERT INTO plugent.publication_versions (account_id,version,created_at,updated_at)
    VALUES (tenant,1,now(),now()) ON CONFLICT (account_id) DO UPDATE
    SET version = plugent.publication_versions.version + 1, updated_at = now();
  IF TG_TABLE_NAME = 'catalogue_items' AND (TG_OP = 'DELETE' OR row_data->>'status' <> 'visible') THEN
    DELETE FROM plugent.live_catalogue_items WHERE account_id = tenant AND id = OLD.id;
    DELETE FROM plugent.live_catalogue_variants WHERE account_id = tenant AND catalogue_item_id = OLD.id;
    DELETE FROM plugent.live_knowledge_entries WHERE account_id = tenant AND catalogue_item_id = OLD.id;
  ELSIF TG_TABLE_NAME = 'catalogue_items' AND TG_OP = 'UPDATE' THEN
    IF row_data->>'price_mode' <> 'fixed' OR row_data->>'price_bdt' IS NULL THEN
      UPDATE plugent.live_catalogue_items SET price_mode = 'quote', price_bdt = NULL WHERE account_id = tenant AND id = OLD.id;
    END IF;
    IF prior->>'stock' IS NOT NULL AND row_data->>'stock' IS NULL THEN
      UPDATE plugent.live_catalogue_items SET stock = NULL WHERE account_id = tenant AND id = OLD.id;
    END IF;
    IF EXISTS (SELECT FROM jsonb_object_keys(prior->'custom_fields') k WHERE NOT (row_data->'custom_fields' ? k)) THEN
      UPDATE plugent.live_catalogue_items SET custom_fields = '{}' WHERE account_id = tenant AND id = OLD.id;
    END IF;
  ELSIF TG_TABLE_NAME = 'knowledge_entries' AND (TG_OP = 'DELETE' OR row_data->>'active' = 'false'
      OR row_data->>'private_entry' = 'true' OR row_data->>'lost_variant' = 'true'
      OR prior->>'expires_at' IS DISTINCT FROM row_data->>'expires_at'
      OR prior->>'starts_at' IS DISTINCT FROM row_data->>'starts_at'
      OR prior->>'topic_id' IS DISTINCT FROM row_data->>'topic_id'
      OR prior->>'catalogue_item_id' IS DISTINCT FROM row_data->>'catalogue_item_id'
      OR prior->>'variant_id' IS DISTINCT FROM row_data->>'variant_id'
      OR prior->>'category' IS DISTINCT FROM row_data->>'category') THEN
    DELETE FROM plugent.live_knowledge_entries WHERE account_id = tenant AND id = OLD.id;
  ELSIF TG_TABLE_NAME = 'shop_fields' AND (TG_OP = 'DELETE' OR row_data->>'publication' <> 'published') THEN
    DELETE FROM plugent.live_shop_fields WHERE account_id = tenant AND id = OLD.id;
    DELETE FROM plugent.live_knowledge_entries WHERE account_id = tenant AND topic_id = OLD.id;
    UPDATE plugent.live_catalogue_items SET price_mode = 'quote', price_bdt = NULL, stock = NULL
      WHERE account_id = tenant AND id IN (SELECT catalogue_item_id FROM plugent.live_catalogue_variants
        WHERE account_id = tenant AND options ? (prior->>'storage_key'));
    DELETE FROM plugent.live_catalogue_variants WHERE account_id = tenant AND options ? (prior->>'storage_key');
    UPDATE plugent.live_catalogue_items SET custom_fields = custom_fields - (prior->>'storage_key')
      WHERE account_id = tenant AND custom_fields ? (prior->>'storage_key');
  ELSIF TG_TABLE_NAME = 'catalogue_variants' AND TG_OP <> 'INSERT' AND
      (TG_OP = 'DELETE' OR prior->'options' IS DISTINCT FROM row_data->'options'
       OR prior->>'catalogue_item_id' IS DISTINCT FROM row_data->>'catalogue_item_id'
       OR (prior->>'price_bdt' IS NOT NULL AND row_data->>'price_bdt' IS NULL)
       OR (prior->>'stock' IS NOT NULL AND row_data->>'stock' IS NULL)) THEN
    DELETE FROM plugent.live_catalogue_variants WHERE account_id = tenant AND id = OLD.id;
    DELETE FROM plugent.live_knowledge_entries WHERE account_id = tenant AND variant_id = OLD.id;
    UPDATE plugent.live_catalogue_items SET price_bdt = NULL, price_mode = 'quote', stock = NULL
      WHERE account_id = tenant AND id = OLD.catalogue_item_id;
  ELSIF TG_TABLE_NAME = 'business_settings' AND TG_OP <> 'INSERT' AND
      (TG_OP = 'DELETE' OR row_data->>'fulfillment_method' = 'pickup'
       OR prior->>'delivery_mode' IS DISTINCT FROM row_data->>'delivery_mode'
       OR EXISTS (SELECT FROM jsonb_each_text(prior) e WHERE e.key LIKE '%fee%'
          AND e.value IS NOT NULL AND (row_data->>e.key IS NULL OR row_data->>e.key = 'false' AND e.value = 'true'))) THEN
    IF row_data->>'fulfillment_method' = 'pickup' THEN
      UPDATE plugent.live_business_settings SET fulfillment_method = 'pickup',
        delivery_fee_bdt = 0, flat_fee_confirmed = false, delivery_fee_inside_dhaka_bdt = NULL, delivery_fee_outside_dhaka_bdt = NULL
        WHERE account_id = tenant;
    ELSE
      DELETE FROM plugent.live_business_settings WHERE account_id = tenant;
    END IF;
  END IF;
  RETURN coalesce(NEW, OLD);
END $$;
REVOKE ALL ON FUNCTION plugent.bump_publication_version() FROM PUBLIC;
