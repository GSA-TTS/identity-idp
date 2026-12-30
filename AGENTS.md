# Notes for coding agents

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/backend.md](docs/backend.md) before changing code.

## Analytics for new user-facing behavior

If your change adds or changes a button, link, step, or option that can change where a person goes next, add an analytics event for it in the same change. Don't leave it for a follow-up.

- Add a documented method to `app/services/analytics_events.rb`, named after the event.
- For a browser-only click, wrap the element in `ClickObserverComponent` and add the event name to `ALLOWED_EVENTS` in `app/controllers/frontend_log_controller.rb`.
- Add a spec that the event is logged, and run `make lint_analytics_events`.

## Pull requests

- Include a `changelog:` line in a commit message (see `scripts/changelog_check.rb`).
- Include before/after screenshots for visual changes.
