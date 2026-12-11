-- Spider Market - PostgreSQL starter schema
-- This is a starting schema, not a production-ready financial ledger.
-- Apply migrations only after review, backups, and security configuration.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TYPE user_status AS ENUM ('pending','active','suspended','closed');
CREATE TYPE account_role AS ENUM ('customer','merchant','admin');
CREATE TYPE order_status AS ENUM ('pending','confirmed','processing','shipped','completed','cancelled','refunded');
CREATE TYPE wallet_status AS ENUM ('pending','active','restricted','closed');
CREATE TYPE ledger_entry_status AS ENUM ('pending','posted','reversed','failed');
CREATE TYPE withdrawal_status AS ENUM ('requested','under_review','approved','processing','completed','rejected','cancelled');

CREATE TABLE users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email VARCHAR(254) NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  full_name VARCHAR(160) NOT NULL,
  phone VARCHAR(40),
  role account_role NOT NULL DEFAULT 'customer',
  status user_status NOT NULL DEFAULT 'pending',
  preferred_language VARCHAR(5) NOT NULL DEFAULT 'ar',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE merchant_profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL UNIQUE REFERENCES users(id),
  store_name VARCHAR(180) NOT NULL,
  store_slug VARCHAR(200) NOT NULL UNIQUE,
  description TEXT,
  country_code CHAR(2),
  commission_rate NUMERIC(7,4) NOT NULL DEFAULT 5.0000 CHECK (commission_rate >= 0 AND commission_rate <= 100),
  status VARCHAR(24) NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE categories (
  id BIGSERIAL PRIMARY KEY,
  parent_id BIGINT REFERENCES categories(id),
  name_ar VARCHAR(120) NOT NULL,
  name_en VARCHAR(120),
  slug VARCHAR(140) NOT NULL UNIQUE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id UUID NOT NULL REFERENCES merchant_profiles(id),
  category_id BIGINT REFERENCES categories(id),
  name_ar VARCHAR(220) NOT NULL,
  name_en VARCHAR(220),
  description TEXT,
  sku VARCHAR(100),
  price NUMERIC(20,8) NOT NULL CHECK (price >= 0),
  currency_code VARCHAR(12) NOT NULL,
  stock_quantity INTEGER NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
  status VARCHAR(20) NOT NULL DEFAULT 'draft',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (merchant_id, sku)
);

CREATE TABLE product_images (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  image_url TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id UUID NOT NULL REFERENCES users(id),
  order_number BIGSERIAL UNIQUE,
  status order_status NOT NULL DEFAULT 'pending',
  subtotal NUMERIC(20,8) NOT NULL CHECK (subtotal >= 0),
  shipping_total NUMERIC(20,8) NOT NULL DEFAULT 0 CHECK (shipping_total >= 0),
  grand_total NUMERIC(20,8) NOT NULL CHECK (grand_total >= 0),
  currency_code VARCHAR(12) NOT NULL,
  shipping_address JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE order_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES products(id),
  merchant_id UUID NOT NULL REFERENCES merchant_profiles(id),
  product_name_snapshot VARCHAR(220) NOT NULL,
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  unit_price NUMERIC(20,8) NOT NULL CHECK (unit_price >= 0),
  line_total NUMERIC(20,8) NOT NULL CHECK (line_total >= 0),
  currency_code VARCHAR(12) NOT NULL
);

CREATE TABLE supported_assets (
  code VARCHAR(12) PRIMARY KEY,
  display_name VARCHAR(80) NOT NULL,
  asset_type VARCHAR(20) NOT NULL CHECK (asset_type IN ('fiat','crypto','stablecoin')),
  decimals SMALLINT NOT NULL CHECK (decimals BETWEEN 0 AND 18),
  is_enabled BOOLEAN NOT NULL DEFAULT TRUE
);

INSERT INTO supported_assets(code,display_name,asset_type,decimals) VALUES
 ('USD','US Dollar','fiat',2),
 ('USDT','Tether','stablecoin',6),
 ('BTC','Bitcoin','crypto',8),
 ('ETH','Ethereum','crypto',18),
 ('USDC','USD Coin','stablecoin',6),
 ('BNB','BNB','crypto',18)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE blockchain_networks (
  id BIGSERIAL PRIMARY KEY,
  network_code VARCHAR(40) NOT NULL UNIQUE,
  display_name VARCHAR(100) NOT NULL,
  is_enabled BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE supported_asset_networks (
  asset_code VARCHAR(12) NOT NULL REFERENCES supported_assets(code),
  network_id BIGINT NOT NULL REFERENCES blockchain_networks(id),
  deposit_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  withdrawal_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY(asset_code, network_id)
);

CREATE TABLE wallets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id UUID NOT NULL REFERENCES users(id),
  merchant_id UUID REFERENCES merchant_profiles(id),
  asset_code VARCHAR(12) NOT NULL REFERENCES supported_assets(code),
  status wallet_status NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(owner_user_id, merchant_id, asset_code)
);

CREATE TABLE wallet_addresses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wallet_id UUID NOT NULL REFERENCES wallets(id),
  network_id BIGINT NOT NULL REFERENCES blockchain_networks(id),
  address TEXT NOT NULL,
  address_tag VARCHAR(120),
  provider_reference TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(network_id,address)
);

-- Ledger model: posted journal entries should be immutable.
CREATE TABLE ledger_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  account_code VARCHAR(60) NOT NULL UNIQUE,
  owner_user_id UUID REFERENCES users(id),
  merchant_id UUID REFERENCES merchant_profiles(id),
  asset_code VARCHAR(12) NOT NULL REFERENCES supported_assets(code),
  account_kind VARCHAR(30) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE ledger_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  external_reference VARCHAR(180) UNIQUE,
  transaction_type VARCHAR(40) NOT NULL,
  status ledger_entry_status NOT NULL DEFAULT 'pending',
  description TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  posted_at TIMESTAMPTZ
);

CREATE TABLE ledger_lines (
  id BIGSERIAL PRIMARY KEY,
  transaction_id UUID NOT NULL REFERENCES ledger_transactions(id),
  account_id UUID NOT NULL REFERENCES ledger_accounts(id),
  debit_amount NUMERIC(28,12) NOT NULL DEFAULT 0 CHECK (debit_amount >= 0),
  credit_amount NUMERIC(28,12) NOT NULL DEFAULT 0 CHECK (credit_amount >= 0),
  CHECK ((debit_amount = 0) <> (credit_amount = 0))
);

CREATE TABLE withdrawal_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wallet_id UUID NOT NULL REFERENCES wallets(id),
  asset_code VARCHAR(12) NOT NULL REFERENCES supported_assets(code),
  network_id BIGINT REFERENCES blockchain_networks(id),
  destination_address TEXT NOT NULL,
  amount NUMERIC(28,12) NOT NULL CHECK (amount > 0),
  fee_amount NUMERIC(28,12) NOT NULL DEFAULT 0 CHECK (fee_amount >= 0),
  status withdrawal_status NOT NULL DEFAULT 'requested',
  requested_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  reviewed_at TIMESTAMPTZ,
  provider_reference TEXT
);

CREATE TABLE custody_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ledger_transaction_id UUID REFERENCES ledger_transactions(id),
  provider_name VARCHAR(100) NOT NULL,
  provider_reference VARCHAR(180) NOT NULL UNIQUE,
  asset_code VARCHAR(12) NOT NULL REFERENCES supported_assets(code),
  network_id BIGINT REFERENCES blockchain_networks(id),
  amount NUMERIC(28,12) NOT NULL CHECK (amount > 0),
  status VARCHAR(30) NOT NULL,
  raw_event JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE audit_logs (
  id BIGSERIAL PRIMARY KEY,
  actor_user_id UUID REFERENCES users(id),
  action VARCHAR(100) NOT NULL,
  entity_type VARCHAR(80),
  entity_id TEXT,
  ip_address INET,
  metadata JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_products_merchant_status ON products(merchant_id,status);
CREATE INDEX idx_products_category ON products(category_id);
CREATE INDEX idx_orders_customer_created ON orders(customer_id,created_at DESC);
CREATE INDEX idx_order_items_merchant ON order_items(merchant_id);
CREATE INDEX idx_wallets_owner ON wallets(owner_user_id);
CREATE INDEX idx_ledger_lines_account ON ledger_lines(account_id);
CREATE INDEX idx_audit_logs_created ON audit_logs(created_at DESC);

-- Important production requirements:
-- 1) Enforce balanced journal transactions in trusted backend code/DB procedure.
-- 2) Never store plaintext passwords, seed phrases, private keys, or card data.
-- 3) Use a licensed custody/payment provider; do not custody crypto keys in this app.
-- 4) Add row-level security or strict tenant authorization before production.
-- 5) Add migrations, backup/restore testing, monitoring, KYC/AML and legal review.
