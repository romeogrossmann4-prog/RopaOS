# RopaOS Licensing — Recommendation and Pending Decision

Status: **pending founder approval.** No licence has been applied to original
RopaOS code. There is no `LICENSE` file in the repository yet.

## Recommendation

Use the **MIT License** for original RopaOS code (for example the build scripts,
`ropa-init`, Ropa-specific services, the compositor, desktop shell, installer
and applications), provided that the founders approve it.

Reasons:

- MIT is short, well known and easy to comply with.
- It allows use, modification, distribution, private use and sublicensing,
  including in commercial and proprietary contexts.
- It has low friction for contributors and for projects that reuse RopaOS
  tooling.
- It is compatible with bundling separately licensed upstream components.

If the founders prefer a patent grant for original code, **Apache-2.0** is a
reasonable alternative. It is longer and adds notice and patent terms.

## Upstream components

This recommendation applies only to original RopaOS code. It does not change
any upstream licence.

- Every upstream component keeps its own licence and copyright notices.
- The licence of each component is recorded in `architecture/DEPENDENCIES.md`
  and the pinned manifests in `manifests/`.
- Built images must include the required licence texts and notices for the
  components they contain.
- Some components have copyleft or other terms that constrain distribution
  (for example GPL, LGPL, OFL for fonts, and binary firmware licences). The
  founders should review the combined distribution before any public release.
- Do not bundle proprietary software without a licence.

## What is needed to finalize

1. Founders choose the licence for original RopaOS code.
2. Add a `LICENSE` file with the chosen licence text.
3. State the licence in `README.md`.
4. Confirm that all contributors agree to the selected licence.
5. Add a third-party notices and source-offer process for release images.

Until these steps are complete, treat the repository as "all rights reserved"
by the founders, while the separate upstream licences of bundled and pinned
components still apply to those components.
