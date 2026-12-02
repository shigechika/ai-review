# Changelog

## [1.13.0](https://github.com/shigechika/ai-review/compare/v1.12.0...v1.13.0) (2026-12-02)


### Features

* on-demand re-review via workflow_dispatch with pr-number and force ([#78](https://github.com/shigechika/ai-review/issues/78)) ([ad4972c](https://github.com/shigechika/ai-review/commit/ad4972cfd0b4fae2b692c46964b92b55d4604e0f))

## [1.12.0](https://github.com/shigechika/ai-review/compare/v1.11.0...v1.12.0) (2026-12-02)


### Features

* route the review model by tier (docs / default / high paths) ([#75](https://github.com/shigechika/ai-review/issues/75)) ([88d2f0e](https://github.com/shigechika/ai-review/commit/88d2f0eba0fe20d17ca7e317f27cc86064fdca1b))

## [1.11.0](https://github.com/shigechika/ai-review/compare/v1.10.0...v1.11.0) (2026-11-18)


### Features

* default model to gpt-6.2-sol ([#73](https://github.com/shigechika/ai-review/issues/73)) ([957c081](https://github.com/shigechika/ai-review/commit/957c0811eff0f5e1654a3d4d254496786e5bca11))

## [1.10.0](https://github.com/shigechika/ai-review/compare/v1.9.1...v1.10.0) (2026-10-01)


### Features

* default model to gpt-6.1-sol ([#71](https://github.com/shigechika/ai-review/issues/71)) ([825bffe](https://github.com/shigechika/ai-review/commit/825bffe607971f8897274e66a7be5a5a61fdd74c))

## [1.9.1](https://github.com/shigechika/ai-review/compare/v1.9.0...v1.9.1) (2026-09-06)


### Bug Fixes

* make import following and prior-review replay opt-in ([#69](https://github.com/shigechika/ai-review/issues/69)) ([92b71b7](https://github.com/shigechika/ai-review/commit/92b71b7470942232ffa9e2268cbbbf35b6d0e5a8))

## [1.9.0](https://github.com/shigechika/ai-review/compare/v1.8.0...v1.9.0) (2026-09-06)


### Features

* report redundancy the diff leaves behind, and read a prior reviewer's comments ([#66](https://github.com/shigechika/ai-review/issues/66)) ([c62933b](https://github.com/shigechika/ai-review/commit/c62933bcf798ffa1dae5b91822313167b2cd706d))

## [1.8.0](https://github.com/shigechika/ai-review/compare/v1.7.0...v1.8.0) (2026-09-06)


### Features

* check the README against the diff in code-mode, and lift two stale caps ([#64](https://github.com/shigechika/ai-review/issues/64)) ([e4a800b](https://github.com/shigechika/ai-review/commit/e4a800b0e0f70b0d1ab0689c4d74b1a2804da9e7))

## [1.7.0](https://github.com/shigechika/ai-review/compare/v1.6.0...v1.7.0) (2026-09-06)


### Features

* post each finding as an inline review comment on the line it names ([#62](https://github.com/shigechika/ai-review/issues/62)) ([b4f8b77](https://github.com/shigechika/ai-review/commit/b4f8b770645c74e6c4737b24784b25c9561b29f6))

## [1.6.0](https://github.com/shigechika/ai-review/compare/v1.5.1...v1.6.0) (2026-09-06)


### Features

* attach the modules the changed files import (code-mode) ([#60](https://github.com/shigechika/ai-review/issues/60)) ([188a238](https://github.com/shigechika/ai-review/commit/188a2381a52591440d5cb7cb51b7bbf280a35e1c))

## [1.5.1](https://github.com/shigechika/ai-review/compare/v1.5.0...v1.5.1) (2026-08-13)


### Bug Fixes

* distinguish fetch failure from absence, and unreadable verdicts from clean ones ([#56](https://github.com/shigechika/ai-review/issues/56)) ([0f11e92](https://github.com/shigechika/ai-review/commit/0f11e9237d0cb4dbe42a1bb6ae94ff87686b1e4e))

## [1.5.0](https://github.com/shigechika/ai-review/compare/v1.4.3...v1.5.0) (2026-08-10)


### Features

* support REVIEW.md as a repository-specific review override ([#47](https://github.com/shigechika/ai-review/issues/47)) ([10d40d8](https://github.com/shigechika/ai-review/commit/10d40d89c6ebfacee0cdef8b00d823b874d8f2b1))

## [1.4.3](https://github.com/shigechika/ai-review/compare/v1.4.2...v1.4.3) (2026-08-09)


### Bug Fixes

* close 3 advisory edge cases in lint-embedded-shell.py ([#44](https://github.com/shigechika/ai-review/issues/44)) ([fe2e7ca](https://github.com/shigechika/ai-review/commit/fe2e7ca596ef594eec02a776dd079d13ab52ab46))

## [1.4.2](https://github.com/shigechika/ai-review/compare/v1.4.1...v1.4.2) (2026-08-09)


### Bug Fixes

* detect README rename via previous_filename, not just current path ([#42](https://github.com/shigechika/ai-review/issues/42)) ([fb651f8](https://github.com/shigechika/ai-review/commit/fb651f87bd81eab5de8ea247f53f6db41d725544))

## [1.4.1](https://github.com/shigechika/ai-review/compare/v1.4.0...v1.4.1) (2026-08-09)


### Bug Fixes

* trust same-repo PRs on private repos over author_association ([#38](https://github.com/shigechika/ai-review/issues/38)) ([c406276](https://github.com/shigechika/ai-review/commit/c406276d5cd5d63cc0fbe11df556d0050009eaf7))

## [1.4.0](https://github.com/shigechika/ai-review/compare/v1.3.1...v1.4.0) (2026-08-08)


### Features

* detect README.md/README.ja.md claim mismatches in docs-mode ([#34](https://github.com/shigechika/ai-review/issues/34)) ([5a547b7](https://github.com/shigechika/ai-review/commit/5a547b7efd73dc472e8924531efe235c9e3a585f))

## [1.3.1](https://github.com/shigechika/ai-review/compare/v1.3.0...v1.3.1) (2026-08-08)


### Bug Fixes

* add explicit contents: read to the pr-gate.yml caller recipe ([#31](https://github.com/shigechika/ai-review/issues/31)) ([4796658](https://github.com/shigechika/ai-review/commit/4796658b629ddb1f42c1cfa5dbe47e6282f3ab76))

## [1.3.0](https://github.com/shigechika/ai-review/compare/v1.2.1...v1.3.0) (2026-08-08)


### Features

* add pr-gate.yml, admission control for unsolicited PRs ([#28](https://github.com/shigechika/ai-review/issues/28)) ([92d68db](https://github.com/shigechika/ai-review/commit/92d68db513f261ae13a4809caea5c5433282b1fd))


### Bug Fixes

* don't label same-repo release-please PRs in pr-gate.yml ([#30](https://github.com/shigechika/ai-review/issues/30)) ([6dcb2c7](https://github.com/shigechika/ai-review/commit/6dcb2c7b047b8b8fcfe9be29c416ac027a4fd259))

## [1.2.1](https://github.com/shigechika/ai-review/compare/v1.2.0...v1.2.1) (2026-08-08)


### Bug Fixes

* sweep orphan sticky comments on skip paths too, not only full reviews ([#26](https://github.com/shigechika/ai-review/issues/26)) ([d61271b](https://github.com/shigechika/ai-review/commit/d61271ba5d4b562704bce4c15138f5786fe116de))

## [1.2.0](https://github.com/shigechika/ai-review/compare/v1.1.3...v1.2.0) (2026-08-07)


### Features

* repost the sticky comment at the bottom instead of editing in place ([#24](https://github.com/shigechika/ai-review/issues/24)) ([3278cc0](https://github.com/shigechika/ai-review/commit/3278cc01c84798472d25f498d929482a7454876a))

## [1.1.3](https://github.com/shigechika/ai-review/compare/v1.1.2...v1.1.3) (2026-08-07)


### Bug Fixes

* add timeout-minutes to CI jobs to prevent silent multi-hour hangs ([#18](https://github.com/shigechika/ai-review/issues/18)) ([850e242](https://github.com/shigechika/ai-review/commit/850e242bfdcbb0766679e69b09630b50fb844fc4))
* mask GitHub Actions expressions before shellchecking (PR [#17](https://github.com/shigechika/ai-review/issues/17) finding) ([#22](https://github.com/shigechika/ai-review/issues/22)) ([eb6415f](https://github.com/shigechika/ai-review/commit/eb6415f62bb49554dedb6bb3adea8c49b69eb3c3))
* replace actionlint's install script with a bounded direct download ([#20](https://github.com/shigechika/ai-review/issues/20)) ([bb3315d](https://github.com/shigechika/ai-review/commit/bb3315d14103aeb9c8d9dc04bb345454983c60c5))
* surface malformed severity lines in the rendered review comment ([#17](https://github.com/shigechika/ai-review/issues/17)) ([3ab6dd4](https://github.com/shigechika/ai-review/commit/3ab6dd442d6a7905fe3ae161e8f4b784e0db561e))
* work around actionlint's shellcheck-integration deadlock ([#21](https://github.com/shigechika/ai-review/issues/21)) ([7ceb1f4](https://github.com/shigechika/ai-review/commit/7ceb1f4267a4cd2d70cbf13974d6087a011fe0bd))

## [1.1.2](https://github.com/shigechika/ai-review/compare/v1.1.1...v1.1.2) (2026-08-06)


### Bug Fixes

* severity-aware eviction in the 80-entry ledger cap ([#11](https://github.com/shigechika/ai-review/issues/11)) ([db50697](https://github.com/shigechika/ai-review/commit/db5069745450f475dc223c834f09125144448e60))

## [1.1.1](https://github.com/shigechika/ai-review/compare/v1.1.0...v1.1.1) (2026-08-06)


### Bug Fixes

* verdict was blind to persisted open findings' severity across rounds ([#9](https://github.com/shigechika/ai-review/issues/9)) ([62eeccc](https://github.com/shigechika/ai-review/commit/62eeccc305f08fddcad792a9883288e41482c2c7))

## [1.1.0](https://github.com/shigechika/ai-review/compare/v1.0.0...v1.1.0) (2026-08-06)


### Features

* docs-mode — review documentation-only PRs against cited sources ([#6](https://github.com/shigechika/ai-review/issues/6)) ([93bbbbd](https://github.com/shigechika/ai-review/commit/93bbbbd31a4edcbea6468fa7930bd71ea3d0f272))

## v1.0.0 (2026-08-06)

Initial release.

- Reusable workflow (`on: workflow_call`) for advisory AI code review via an
  OpenAI-compatible endpoint (Azure AI Foundry v1 API).
- Sticky comment with a cross-round findings ledger, delta rounds on
  `synchronize`, docs-only skip, severity verdict.
- Reporting bar + skeptical verifier pass; both calls share the same context
  (guidance, changed-file attachments, capped diff).
- Repository guidance sent whole under byte caps, read at the PR base
  revision; changed files attached whole at the PR head under a deny-list
  (guidance / secrets / binaries / bulk data) with honest truncation
  headers.
- `reasoning_effort` per call with a one-shot HTTP-400 fallback;
  `finish_reason=length` surfaced; `off` sentinel to disable.
- `language` input / `AI_REVIEW_LANG` variable (en|ja) for the finding
  prose.
