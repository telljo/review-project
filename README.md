# Bookshelf

Bookshelf is a Rails app for tracking books and writing reviews, with Hotwire for
the UI and PostgreSQL/Redis backing the app locally and in production.

## Requirements

- Ruby 4.0.10
- Bundler 4.0.22
- Node.js 24.24.0 or newer within the 24.x series
- Yarn 1.22.19
- PostgreSQL
- Redis

## Local setup

1. Copy `.env.example` to `.env` and fill in `GOOGLE_BOOKS_API_KEY`.
2. Make sure PostgreSQL and Redis are running locally.
3. Run `bin/setup`.
4. Start the app with `bin/dev`.

`bin/dev` will choose an available app port automatically and start Rails, the JS
watcher, the CSS watcher, and Redis when needed.

## Common commands

- `bin/setup` installs gems and JS packages, then prepares the database.
- `bin/dev` starts the local development stack.
- `bundle exec rspec` runs the Rails tests.
- `yarn test:js` runs the JavaScript tests.
- `bundle exec rubocop` runs the Ruby linter.

## Production configuration

Set these environment variables in production:

- `DATABASE_URL`
- `RAILS_MASTER_KEY`
- `REDIS_URL`

Fly forwards the original request scheme to Rails. Production enforces HTTPS,
marks cookies secure and sends HSTS for 365 days on the requested host.

Reviews support formatted text and links. Rails does not mount Active Storage
routes, the editor omits the upload adapter, and review validation rejects
embedded files and media. Setting storage credentials alone cannot enable uploads.

### Request limits

| Activity | Limit | Grouped by |
| --- | --- | --- |
| Sign-in attempts | 10 per minute | IP address |
| Registrations | 5 per hour | IP address |
| Searches and selection lookups | 30 per minute | IP address |
| Review writes | 20 per minute | Reader |
| Collection writes across all shelves | 60 per minute | Reader |

Excess requests return HTTP 429 with a `Retry-After` header. Production uses
the existing `REDIS_URL` with a separate key namespace. During a Redis outage,
limits apply independently on each server until the shared store recovers.
Development and tests use in-memory counters.

## Account and catalogue policies

New and changed passwords require at least 15 characters and must fit within
bcrypt's 72-byte limit. Common passwords are checked against a bundled list
without sending passwords to a third party. Existing passwords continue to work.
Changing a password revokes other sessions, including remembered logins.

Sessions time out after 30 minutes of inactivity unless the reader selects
Remember me, which lasts up to 14 days. Email verification and password resets
remain disabled until transactional email is configured.

Usernames, shelves, reading status and reviews are public. Rails filters search
terms, signed result tokens, catalogue metadata and review content from request
parameters in logs. Infrastructure access logs need their own retention and
query-string policies.

Saving an external result requires a server-signed snapshot valid for 30 minutes
or an exact provider lookup after sign-in. Existing editions use the local
catalogue. Only valid ISBN-13 records can be imported. ISBN-10 searches still
work through Google Books. Cover images must use approved Google hosts and HTTPS.

## Deployment

Pushes to `main` now build in GitHub Actions and automatically deploy to Fly.io
after the build job succeeds.

To enable this, add a repository secret named `FLY_API_TOKEN` in GitHub with a deploy token for the Fly app.

## Notes

- Review broadcasts depend on Redis in production.
- Rich text file/image attachments are disabled.
- Local Redis snapshots such as `dump.rdb` are intentionally ignored.
