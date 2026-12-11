# Backend (to be implemented)

This folder documents the intended API boundary. GitHub Pages cannot run this service.
Deploy the API to a server/container platform and connect it to PostgreSQL.

Suggested stack:
- Python 3.12 + Django REST Framework
- PostgreSQL 16+
- Redis for queues/cache (optional)
- Object storage for product images
- A licensed payment/custody provider for any real-money or crypto operations

## Initial API groups
- `POST /api/v1/auth/register`
- `POST /api/v1/auth/login`
- `GET /api/v1/catalog/products`
- `GET /api/v1/merchants/{slug}`
- `POST /api/v1/orders`
- `GET /api/v1/customer/orders`
- `GET /api/v1/merchant/orders`
- `GET /api/v1/wallets`
- `GET /api/v1/wallets/{id}/transactions`
- `POST /api/v1/withdrawals`

## Security baseline
- HTTPS only; short-lived access tokens and rotating refresh tokens.
- Password hashing with Argon2id.
- Server-side authorization on every resource; never trust role or price values from browser.
- Rate limiting, CSRF protection where cookie auth is used, input validation and audit logging.
- Idempotency keys for payment, order and withdrawal requests.
- Signed webhook verification from payment/custody providers.
- Multi-factor authentication for merchant/admin and withdrawal changes.
- Secrets only in environment variables/secret manager, never in Git.

No real wallet, payment, custody, deposit or withdrawal integration is included in this starter package.
