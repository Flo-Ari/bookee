# bookee · 小书记账
- Android first, Flutter; web is a QA preview, not the production ledger.
- Offline SQLite is authoritative; only explicit user actions may call cloud endpoints.
- Keep money as integer cents in SQLite. Portable XLSX uses yuan. Never invent transaction details from annual totals.
- Never commit real ledgers, access tokens, signing keys, or backup files. Browser previews use simulated data.
- Before tagging: flutter analyze, flutter test, cloud worker tests, browser smoke tests; record any tests not run.
- Maintain stable Android applicationId and signing key. Increment versionCode for signed releases.
- Git is SHA-1; generate SHA-256 only for release assets, verify SHA-256 and the Android package signature before installation.
- Changes to schema require tested migrations and backup/restore coverage. Use Apache-2.0 for original code.

- The fixed data contract and migration rules in `docs/data-contract.md` are authoritative. Do not change fields, meanings or storage units without explicit user approval; retain legacy data and require migration regression tests before release.

- Publish only version-numbered releases (no test/stable labels), with APK and verification metadata. Keep only the latest three version tags and associated release assets; do not purge source commits or ledger data.

- iOS: generate platform with tools/prepare_ios.py; preserve bundle ID cn.personal.ledger.bookee. Release only device IPA without embedded user provisioning; SideStore owns personal signing. Never collect Apple credentials or pairing files. iOS update manifest and source are distinct from Android.
