# Instructions for coding agents

This is the Login.gov identity provider, a Ruby on Rails application that handles sign-in and identity verification for the public. The [README](README.md) says how to run it and where things are. People follow [CONTRIBUTING.md](CONTRIBUTING.md), and so do you.

## Before you change something

- **Keep personal information out of logs.** That includes analytics events and anything in a `FormResponse`.
- **Put text in all four languages.** Strings live in `config/locales`, not in code. Run `make normalize_yaml` after editing them.
- **Add a changelog line.** One commit in each pull request needs one, as `changelog: Category, Subcategory, Description`. The category is `User-Facing Improvements`, `Bug Fixes`, `Internal`, or `Upcoming Features`. See [Changelog Messages](CONTRIBUTING.md#changelog-messages).

## Check your work

Run only the files you changed. The full suite is slow, and CI runs it.

```sh
bundle exec rspec spec/path/to/file_spec.rb
bundle exec rubocop path/to/file.rb
npx mocha path/to/file.spec.ts
npx eslint path/to/file.ts
```

If you could not run a check, say so in the pull request.
