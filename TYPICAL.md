# Typical Contracts

Typical Contracts is Typical Evening Pictures' e-signature app: this repository,
a fork of [DocuSeal](https://github.com/docusealco/docuseal) (AGPL-3.0 with the
section 7(b) terms in `LICENSE_ADDITIONAL_TERMS`), branded for the studio.

## Where to change it

Development happens in the Hub monorepo, `TypicalEveningPictures/tep-hub`, in
`services/contracts/`. Every push there that touches it is copied onto this
repository's `master` (tep-hub's `contracts-mirror.yml`), which runs CI here and
then builds the image. Do not commit here directly: the next copy replaces it.
The one exception is merging upstream (below).

## What this fork changes

Everything is a thin layer over upstream so `git merge upstream/master` stays easy.

| Area | Files |
| :--- | :--- |
| Name, Source URL | `lib/docuseal.rb` (`APP_NAME`, `SOURCE_CODE_URL`, both overridable by env) |
| Light and dark themes (TEP Golden Hour: gold leads, Josefin Sans + Karla) | `tailwind.config.js`, `tailwind.dynamic.config.js` |
| Dark mode for upstream's hardcoded light colours; document pages stay paper | `app/javascript/typical/theme.scss` (imported by `application.scss`, `form.scss`) |
| Appearance switch (system / light / dark, `tc_theme` cookie) | `public/typical/theme.js`, `app/views/shared/_typical_theme_*.html.erb`, layouts' `data-theme` |
| Brand fonts, self-hosted (the CSP allows only this origin) | `public/typical/fonts.css`, `public/typical/fonts/` (OFL-1.1) |
| Logo, favicons, titles | `app/views/shared/_logo.html.erb`, `app/javascript/template_builder/logo.vue`, `public/*.png`, `public/favicon.*`, `_meta`, `_head_tags`, `_title` |
| Footer: attribution + Source link, once per page | `app/views/shared/_powered_by.html.erb`, `app/views/layouts/application.html.erb` |
| Image build to GHCR | `.github/workflows/typical-image.yml` |
| Sign-in through the Hub login only (code flow + PKCE as `tep-default`, `contracts` Hub app grant checked, users created on first sign-in). No landing page, no password sign-in, reset or change | `app/controllers/tep_auth_controller.rb`, `app/views/tep_auth/`, `config/routes.rb` (`/auth/*`), `sessions_controller.rb`, `passwords_controller.rb`, `dashboard_controller.rb`, `profile/index.html.erb`, `spec/requests/tep_auth_spec.rb` (replaces `spec/system/sign_in_spec.rb`) |
| Logo T drawn from Josefin Sans Bold (the TEP title font); the same mark is the favicon | `_logo.html.erb`, `logo.vue`, `public/favicon.*`, `public/*icon*.png` |
| No test mode, plans, console, upgrade buttons, DocuSeal support links, SAML SSO, SMS, MCP tokens or 2FA; profile shows the Hub name and email (synced on sign-in); "Back to the Hub" in the menu | `_navbar.html.erb`, `_settings_nav.html.erb`, `profile/index.html.erb`, `testing_accounts_controller.rb`, `application_controller.rb` (`leave_test_mode`), `lib/typical_users.rb` |
| Our own versions of DocuSeal Pro features: reminder emails (`app/jobs/send_submitter_reminders_job.rb`, `config/initializers/typical_reminders.rb`, `SubmitterMailer#invitation_reminder_email`), company logo on signing pages (`lib/account_logos.rb`, `account_logos_controller.rb`, `_account_brand`, `*/_docuseal_logo`), bulk send from CSV (`lib/submissions/import_list.rb`, `submissions_import_controller.rb`, `submissions/_list_form`), conditions and formulas (`templates/edit.html.erb`), resend-all, users CSV and reply-to (`lib/ability.rb`) | see each file; specs in `spec/jobs/send_submitter_reminders_job_spec.rb`, `spec/requests/typical_pro_features_spec.rb` |
| MCP with a Hub token: the Glow MCP forwards the person's own Hub sign-in, checked with the login server and the `contracts` Hub grant | `lib/typical_hub_tokens.rb`, `lib/tep_login.rb`, `app/controllers/mcp/mcp_base_controller.rb`, `spec/requests/mcp_hub_token_spec.rb` |

## License duties (do not remove)

- **AGPL-3.0 section 13**: everyone who uses this service over a network is
  offered the source. The footer's **Source** link on every page points at
  this public repository. Keep the repository public and keep the deployed
  image built from what is pushed here.
- **Section 7(b) additional terms**: the original **DocuSeal attribution**
  ("Powered by DocuSeal") stays in every interactive UI.

## Updating from upstream

Merge here, so DocuSeal's history stays in this repository, then bring the
result into tep-hub in the same sitting:

```bash
git remote add upstream https://github.com/docusealco/docuseal.git   # once
git fetch upstream && git merge upstream/master && git push origin master
# then, in tep-hub:
rsync -a --delete --exclude /.git <this checkout>/ services/contracts/
```

tep-hub's next copy then finds nothing to change.

Conflicts are usually in `tailwind.config.js`, `_powered_by.html.erb` or the
layouts' `<html data-theme=...>` line. Push to `master`; the image workflow
builds, starts it, checks `/up` and the attribution, then pushes
`ghcr.io/typicaleveningpictures/typical-contracts:latest`.
