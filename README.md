# Login.gov Identity Provider (IdP)

This is the application behind [secure.login.gov](https://secure.login.gov). People use one Login.gov account to sign in to participating government agencies, and agencies use it to confirm who someone is.

It does four things:

- **Accounts:** creating an account, signing in, multi-factor authentication, and recovery.
- **Identity verification:** checking a person's ID online or at a Post Office, and confirming their phone number or mailing address.
- **Partner sign-in:** sending a signed-in person back to an agency over OpenID Connect or SAML, with only the information they agreed to share.
- **Partner events:** telling agencies about security events and sign-in attempts.

It is a Ruby on Rails application with PostgreSQL, Redis, and background jobs in GoodJob. The front end is server-rendered, with TypeScript web components and some React.

## Run it locally

You need the Ruby version in [`.ruby-version`](.ruby-version), Node.js 22 or later, PostgreSQL, and Redis 7 or later. On macOS, `make setup` installs everything except Ruby.

```sh
make setup   # install dependencies, create config/application.yml, set up the databases
make run     # start the app at http://localhost:3000
```

If setup fails, see [Troubleshooting](docs/troubleshooting.md). For HTTPS, Nix, and everything else, see [Local development](docs/local-development.md).

### Try it

In development, email opens in your browser and texts and calls are listed on a page, instead of being sent.

| To see | Go to |
| --- | --- |
| A sign-in that starts at an agency, with OpenID Connect | <http://localhost:3000/test/oidc/login> |
| The same, with SAML | <http://localhost:3000/test/saml/login> |
| Text messages and phone calls | <http://localhost:3000/test/telephony> |
| Previews of every email | <http://localhost:3000/rails/mailers> |
| Security events sent to agencies | <http://localhost:3000/test/push_notification> |

To watch analytics events as you click around, run `make watch_events`.

## Test and lint

The full suite is slow, so run the files you changed and let CI run the rest.

```sh
bundle exec rspec spec/models/user_spec.rb  # one Ruby spec file
npx mocha app/javascript/packages/time-element/index.spec.ts  # one JavaScript spec file
make lintfix  # fix what can be fixed automatically
make lint     # run every lint check
make test     # run everything
```

## Find your way around

| Path | What is there |
| --- | --- |
| [`app/controllers`](app/controllers) | Pages and API endpoints. Kept small: logic belongs in forms and services. |
| [`app/forms`](app/forms) | Validates what a person or partner submitted and returns a `FormResponse` |
| [`app/services`](app/services) | Business logic |
| [`app/controllers/idv`](app/controllers/idv), [`app/services/idv`](app/services/idv) | The identity verification steps |
| [`app/services/doc_auth`](app/services/doc_auth), [`app/services/proofing`](app/services/proofing) | Clients for the vendors and agencies that check IDs and personal information |
| [`app/controllers/openid_connect`](app/controllers/openid_connect), [`saml_idp_controller.rb`](app/controllers/saml_idp_controller.rb) | The OpenID Connect and SAML endpoints agencies call |
| [`app/services/analytics_events.rb`](app/services/analytics_events.rb) | Every analytics event, with its documentation |
| [`app/jobs`](app/jobs) | Background and scheduled jobs |
| [`app/components`](app/components/README.md) | Reusable page elements |
| [`app/javascript`](app/javascript/packages/README.md) | TypeScript packages and page scripts |
| [`config/application.yml.default`](config/application.yml.default) | Every setting and feature flag, with its default |
| [`config/locales`](config/locales) | Text in English, Spanish, French, and Chinese |

## Learn more

**How it works**

- [Back-end architecture](docs/backend.md)
- [Front-end architecture](docs/frontend.md)
- [Security](docs/SECURITY.md)
- [A/B testing](docs/ab-testing.md)
- [Differences from OpenID Connect](docs/openid-connect-differences.md)
- [Attempts API definition](docs/attempts-api/openapi.yml)
- [Identity verification with digital evidence](docs/idv-digital-evidence.md)
- [Passport chip in the app: production readiness](docs/passport-chip-readiness.md)
- [Verifier agents](docs/verifier-agents.md)

**How to**

- [Develop locally](docs/local-development.md)
- [Test on a phone](docs/mobile.md)
- [Passport chip in the app: production readiness](docs/passport-chip-readiness.md)
- [Upgrade the Acuant SDK](docs/sdk-upgrade.md)
- [Fix a local setup problem](docs/troubleshooting.md)

**Elsewhere**

- [Login.gov developer guide](https://developers.login.gov/), for agencies connecting an application
- [Login.gov Handbook](https://handbook.login.gov/), for how the team works

## Contribute

Read [the contributing guide](CONTRIBUTING.md) before you change something. Coding agents should also read [`AGENTS.md`](AGENTS.md). If you do not work on Login.gov, start with the [guidelines for external contributors](EXTERNAL_CONTRIBUTORS.md).

This project is in the [public domain](LICENSE.md).
