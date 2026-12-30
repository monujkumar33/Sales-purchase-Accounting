# Sales & Purchase Accounting — Setup & Deployment Guide

**Developed by Monuj Kumar**

A responsive, production-ready Sales & Purchase Accounting web application powered by **Supabase** (PostgreSQL + Authentication + Row Level Security + Realtime Sync), **SheetJS (Excel `.xlsx`)**, **jsPDF (A4 PDF)**, and **Chart.js**.

## 1. Create a Supabase Project

1. Go to [supabase.com](https://supabase.com) and create a new project.
2. Save your **Project URL** (e.g., `https://xxxxxxxx.supabase.co`) and **Anon / Publishable Key** from **Project Settings → API**.
3. **Never** put your `service_role` key in frontend HTML or JavaScript.

## 2. Run the Database SQL Scripts

1. Open **SQL Editor** in your Supabase Dashboard.
2. Paste and run `supabase/schema.sql` first.
3. Paste and run `supabase/rls_policies.sql` second.
4. This creates:
   - `businesses`, `user_profiles`, `customers`, `suppliers`, `items`, `sales`, `purchases`
   - Automatic `updated_at` triggers and `on_auth_user_created` profile bootstrap trigger
   - `resolve_login_email(p_identifier)` RPC for username-or-email login
   - Full Row Level Security (RLS) isolating each business's data
   - Realtime replication enabled across all accounting tables

## 3. Configure Supabase Authentication

1. Go to **Authentication → Providers → Email**.
2. Keep **Confirm email** enabled for email verification.
3. Go to **Authentication → URL Configuration**:
   - Set **Site URL** to your deployed site (e.g., `https://yourusername.github.io/sales-purchase-accounting/` or your Netlify URL).
   - Add the same URL under **Redirect URLs** so email verification and password reset links redirect back properly.

## 4. Connect the Website to Supabase

You can connect in either of two ways:
- **In-app UI (recommended for quick setup):** Open `index.html`, click **Configure Supabase** on the login screen, and enter your **Project URL** and **Anon / Publishable Key**.
- **Hardcoded for deployment:** Edit `js/config.js` (or the `DEFAULT_SUPABASE_URL` / `DEFAULT_SUPABASE_ANON_KEY` constants in `index.html`) before deploying to GitHub Pages or Netlify so every device connects automatically without manual entry.

## 5. Multi-User Staff Account Creation

1. The first user who registers creates a new business and becomes **Administrator**.
2. Inside **Users & Roles**, the Administrator can add staff accounts with:
   - Individual login email, username, and temporary password (created via a secondary non-persisting Supabase client so the Admin session stays logged in).
   - Roles: `Administrator`, `Manager`, `Data Entry Operator`, `Viewer`.
   - Module permissions: `Sales`, `Purchase`, `Customer`, `Supplier`, `Item`, `Reports`, `Backup`, `Restore`.
   - Active / Deactivated toggle.

## 6. Deploy to GitHub Pages

1. Create a new GitHub repository and upload all files from this package.
2. Go to **Settings → Pages**.
3. Under **Source**, choose **Deploy from a branch** → `main` → `/ (root)` → **Save**.
4. Copy the live URL and paste it into Supabase **Authentication → URL Configuration → Site URL**.

## 7. Deploy to Netlify

1. Log in to [netlify.com](https://netlify.com).
2. Drag and drop this project folder onto **Sites → Add new site → Deploy manually** (or connect your GitHub repo).
3. Copy the live Netlify URL and add it to Supabase **Authentication → URL Configuration**.

## 8. Features Included

- **Auth:** Email or username login, show/hide password, registration, email verification, forgot/reset password, change password, profile management.
- **Accounting:** Sales Entry, Purchase Entry, live GST & Discount (% or ₹) calculations, Customer Master, Supplier Master, Item Master with automatic stock calculation.
- **Dashboard & 12 Reports:** Sales Register, Purchase Register, Customer-wise Sales, Supplier-wise Purchases, Item-wise Sales, Item-wise Purchases, Tax/GST Report, Discount Report, Receivables Report, Payables Report, Stock Report, Daily & Monthly Summary.
- **Backup & Restore:** Full/module JSON backup & restore, Excel (`.xlsx`) export/import with column mapping & downloadable templates, A4 PDF export & print layouts.
- **Indian Standards:** `DD/MM/YYYY` dates, `₹` Indian numbering system (`en-IN`), Indian States & GST State Codes.
