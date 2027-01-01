# Instructions for coding agents

This is the Login.gov identity provider, a Ruby on Rails application that handles sign-in and identity verification for the public. The [README](README.md) says how to run it and where things are. People follow [CONTRIBUTING.md](CONTRIBUTING.md), and so do you.

## Before you change something

- **Keep personal information out of logs.** That includes analytics events and anything in a `FormResponse`.
- **Put text in all four languages.** Strings live in `config/locales`, not in code. Run `make normalize_yaml` after editing them.
- **Add a changelog line.** One commit in each pull request needs one, as `changelog: Category, Subcategory, Description`. The category is `User-Facing Improvements`, `Bug Fixes`, `Internal`, or `Upcoming Features`. See [Changelog Messages](CONTRIBUTING.md#changelog-messages).

## Analytics for new user-facing behavior

If your change adds or changes a button, link, step, or option that can change where a person goes next, add an analytics event for it in the same change. Don't leave it for a follow-up.

- Add a documented method to `app/services/analytics_events.rb`, named after the event.
- For a browser-only click, wrap the element in `ClickObserverComponent` and add the event name to `ALLOWED_EVENTS` in `app/controllers/frontend_log_controller.rb`.
- Add a spec that the event is logged, and run `make lint_analytics_events`.

## Check your work

Run only the files you changed. The full suite is slow, and CI runs it.

```sh
bundle exec rspec spec/path/to/file_spec.rb
bundle exec rubocop path/to/file.rb
npx mocha path/to/file.spec.ts
npx eslint path/to/file.ts
```

If you could not run a check, say so in the pull request.

## Commits and pushes

Run `make hooks` once. Git then checks each commit and push against [CONTRIBUTING.md](CONTRIBUTING.md#checks-before-you-commit-and-push) and says what to change.

- Write the summary as an instruction that says what changed, and say why under it.
- Push when the work is ready, not after each step. Every push starts all of CI.
- Put a fix for a commit you haven't pushed into that commit, with `git commit --amend` or `--fixup`.
- Merge `main` in only to resolve a conflict.
- Fix what a check finds. Use `--no-verify` only when the check is wrong, and say so in the pull request.
