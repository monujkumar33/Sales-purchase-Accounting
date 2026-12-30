-- ============================================================================
-- Sales & Purchase Accounting — Supabase RLS Policies & Auth RPC Functions
-- Developed by Monuj Kumar
-- Run this script SECOND (after schema.sql) in Supabase SQL Editor
-- ============================================================================

-- Helper functions (SECURITY DEFINER to avoid recursive RLS lookups)
CREATE OR REPLACE FUNCTION public.current_business_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT business_id
  FROM public.user_profiles
  WHERE id = auth.uid() AND is_active = true
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role
  FROM public.user_profiles
  WHERE id = auth.uid() AND is_active = true
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.has_permission(perm_key text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (
      SELECT (role = 'Administrator') OR COALESCE((permissions ->> perm_key)::boolean, false)
      FROM public.user_profiles
      WHERE id = auth.uid() AND is_active = true
      LIMIT 1
    ),
    false
  );
$$;

-- Allow login by username OR email (returns email only for matching active username)
CREATE OR REPLACE FUNCTION public.resolve_login_email(p_identifier text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT email
  FROM public.user_profiles
  WHERE lower(username) = lower(trim(p_identifier))
    AND is_active = true
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public.resolve_login_email(text) FROM public;
GRANT EXECUTE ON FUNCTION public.resolve_login_email(text) TO anon, authenticated;

-- Bootstrap a new business + Administrator profile on first sign-up
CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_business_id uuid;
  v_invited_business_id text;
  v_business_name text;
  v_username text;
  v_full_name text;
  v_role text;
  v_perms jsonb;
BEGIN
  v_invited_business_id := NEW.raw_user_meta_data ->> 'business_id';
  v_business_name := COALESCE(NULLIF(trim(NEW.raw_user_meta_data ->> 'business_name'), ''), 'My Business');
  v_full_name := COALESCE(NULLIF(trim(NEW.raw_user_meta_data ->> 'full_name'), ''), split_part(NEW.email, '@', 1));
  v_username := lower(COALESCE(NULLIF(trim(NEW.raw_user_meta_data ->> 'username'), ''), split_part(NEW.email, '@', 1)));

  -- Ensure unique username
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE lower(username) = v_username) THEN
    v_username := v_username || '_' || substr(replace(NEW.id::text, '-', ''), 1, 6);
  END IF;

  IF v_invited_business_id IS NOT NULL AND v_invited_business_id ~* '^[0-9a-f-]{36}$' THEN
    v_business_id := v_invited_business_id::uuid;
    v_role := COALESCE(NULLIF(NEW.raw_user_meta_data ->> 'role', ''), 'Data Entry Operator');
    v_perms := COALESCE(
      NEW.raw_user_meta_data -> 'permissions',
      '{"sales":true,"purchase":true,"customer":true,"supplier":true,"item":true,"reports":true,"backup":false,"restore":false}'::jsonb
    );
  ELSE
    INSERT INTO public.businesses (name, email)
    VALUES (v_business_name, NEW.email)
    RETURNING id INTO v_business_id;
    v_role := 'Administrator';
    v_perms := '{"sales":true,"purchase":true,"customer":true,"supplier":true,"item":true,"reports":true,"backup":true,"restore":true}'::jsonb;
  END IF;

  INSERT INTO public.user_profiles (id, business_id, username, email, full_name, mobile, role, permissions, is_active)
  VALUES (
    NEW.id,
    v_business_id,
    v_username,
    NEW.email,
    v_full_name,
    COALESCE(NEW.raw_user_meta_data ->> 'mobile', ''),
    v_role,
    v_perms,
    true
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_auth_user();

-- Enable RLS on all tables
ALTER TABLE public.businesses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchases ENABLE ROW LEVEL SECURITY;

-- Businesses Policies
DROP POLICY IF EXISTS businesses_select ON public.businesses;
CREATE POLICY businesses_select ON public.businesses
  FOR SELECT TO authenticated
  USING (id = public.current_business_id());

DROP POLICY IF EXISTS businesses_update ON public.businesses;
CREATE POLICY businesses_update ON public.businesses
  FOR UPDATE TO authenticated
  USING (id = public.current_business_id() AND public.current_user_role() = 'Administrator')
  WITH CHECK (id = public.current_business_id());

-- User Profiles Policies
DROP POLICY IF EXISTS profiles_select ON public.user_profiles;
CREATE POLICY profiles_select ON public.user_profiles
  FOR SELECT TO authenticated
  USING (id = auth.uid() OR business_id = public.current_business_id());

DROP POLICY IF EXISTS profiles_update_self_or_admin ON public.user_profiles;
CREATE POLICY profiles_update_self_or_admin ON public.user_profiles
  FOR UPDATE TO authenticated
  USING (
    (id = auth.uid()) OR
    (business_id = public.current_business_id() AND public.current_user_role() = 'Administrator')
  )
  WITH CHECK (
    business_id = public.current_business_id()
  );

DROP POLICY IF EXISTS profiles_insert_admin ON public.user_profiles;
CREATE POLICY profiles_insert_admin ON public.user_profiles
  FOR INSERT TO authenticated
  WITH CHECK (
    id = auth.uid() OR
    (business_id = public.current_business_id() AND public.current_user_role() = 'Administrator')
  );

-- Customers Policies
DROP POLICY IF EXISTS customers_select ON public.customers;
CREATE POLICY customers_select ON public.customers
  FOR SELECT TO authenticated
  USING (business_id = public.current_business_id() AND public.has_permission('customer'));

DROP POLICY IF EXISTS customers_insert ON public.customers;
CREATE POLICY customers_insert ON public.customers
  FOR INSERT TO authenticated
  WITH CHECK (
    business_id = public.current_business_id()
    AND public.has_permission('customer')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  );

DROP POLICY IF EXISTS customers_update ON public.customers;
CREATE POLICY customers_update ON public.customers
  FOR UPDATE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('customer')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  )
  WITH CHECK (business_id = public.current_business_id());

DROP POLICY IF EXISTS customers_delete ON public.customers;
CREATE POLICY customers_delete ON public.customers
  FOR DELETE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('customer')
    AND public.current_user_role() IN ('Administrator', 'Manager')
  );

-- Suppliers Policies
DROP POLICY IF EXISTS suppliers_select ON public.suppliers;
CREATE POLICY suppliers_select ON public.suppliers
  FOR SELECT TO authenticated
  USING (business_id = public.current_business_id() AND public.has_permission('supplier'));

DROP POLICY IF EXISTS suppliers_insert ON public.suppliers;
CREATE POLICY suppliers_insert ON public.suppliers
  FOR INSERT TO authenticated
  WITH CHECK (
    business_id = public.current_business_id()
    AND public.has_permission('supplier')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  );

DROP POLICY IF EXISTS suppliers_update ON public.suppliers;
CREATE POLICY suppliers_update ON public.suppliers
  FOR UPDATE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('supplier')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  )
  WITH CHECK (business_id = public.current_business_id());

DROP POLICY IF EXISTS suppliers_delete ON public.suppliers;
CREATE POLICY suppliers_delete ON public.suppliers
  FOR DELETE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('supplier')
    AND public.current_user_role() IN ('Administrator', 'Manager')
  );

-- Items Policies
DROP POLICY IF EXISTS items_select ON public.items;
CREATE POLICY items_select ON public.items
  FOR SELECT TO authenticated
  USING (business_id = public.current_business_id() AND public.has_permission('item'));

DROP POLICY IF EXISTS items_insert ON public.items;
CREATE POLICY items_insert ON public.items
  FOR INSERT TO authenticated
  WITH CHECK (
    business_id = public.current_business_id()
    AND public.has_permission('item')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  );

DROP POLICY IF EXISTS items_update ON public.items;
CREATE POLICY items_update ON public.items
  FOR UPDATE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('item')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  )
  WITH CHECK (business_id = public.current_business_id());

DROP POLICY IF EXISTS items_delete ON public.items;
CREATE POLICY items_delete ON public.items
  FOR DELETE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('item')
    AND public.current_user_role() IN ('Administrator', 'Manager')
  );

-- Sales Policies
DROP POLICY IF EXISTS sales_select ON public.sales;
CREATE POLICY sales_select ON public.sales
  FOR SELECT TO authenticated
  USING (business_id = public.current_business_id() AND public.has_permission('sales'));

DROP POLICY IF EXISTS sales_insert ON public.sales;
CREATE POLICY sales_insert ON public.sales
  FOR INSERT TO authenticated
  WITH CHECK (
    business_id = public.current_business_id()
    AND public.has_permission('sales')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  );

DROP POLICY IF EXISTS sales_update ON public.sales;
CREATE POLICY sales_update ON public.sales
  FOR UPDATE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('sales')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  )
  WITH CHECK (business_id = public.current_business_id());

DROP POLICY IF EXISTS sales_delete ON public.sales;
CREATE POLICY sales_delete ON public.sales
  FOR DELETE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('sales')
    AND public.current_user_role() IN ('Administrator', 'Manager')
  );

-- Purchases Policies
DROP POLICY IF EXISTS purchases_select ON public.purchases;
CREATE POLICY purchases_select ON public.purchases
  FOR SELECT TO authenticated
  USING (business_id = public.current_business_id() AND public.has_permission('purchase'));

DROP POLICY IF EXISTS purchases_insert ON public.purchases;
CREATE POLICY purchases_insert ON public.purchases
  FOR INSERT TO authenticated
  WITH CHECK (
    business_id = public.current_business_id()
    AND public.has_permission('purchase')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  );

DROP POLICY IF EXISTS purchases_update ON public.purchases;
CREATE POLICY purchases_update ON public.purchases
  FOR UPDATE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('purchase')
    AND public.current_user_role() IN ('Administrator', 'Manager', 'Data Entry Operator')
  )
  WITH CHECK (business_id = public.current_business_id());

DROP POLICY IF EXISTS purchases_delete ON public.purchases;
CREATE POLICY purchases_delete ON public.purchases
  FOR DELETE TO authenticated
  USING (
    business_id = public.current_business_id()
    AND public.has_permission('purchase')
    AND public.current_user_role() IN ('Administrator', 'Manager')
  );
