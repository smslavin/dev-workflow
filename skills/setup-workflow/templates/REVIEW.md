# Review instructions

Use for every change before merge (`/code-review`, or any review pass). Tag each
finding with its pass.

## Passes

- **Bugs**: logic errors, broken edge cases, <the concurrency, state or parsing paths
  where this repo's bugs have actually landed>.
- **<Domain pass>**: <the one or two invariants a change here must not break: a
  contract other repos consume, a safety or auth path, data that has no other source.
  Phrase each as a question a reviewer can answer from the diff.>
- **Plan compliance**: the diff matches `docs/plans/gh-<n>-*.md` for the issue the PR
  closes: files, order, proof. Unplanned files changed, or "Proof" items not
  demonstrated, are Important.
- **Boundaries**: <what this repo must not contain or depend on, per CLAUDE.md>; a
  CLAUDE.md statement this change made false.

## What Important means

Important: would break behavior, <break the domain invariants above>, or contradict
the accepted plan. Everything else, including style and naming, is a Nit.

## Cap the nits

At most five nits; summarize the rest as a count.

## Do not report

<Generated or vendored paths>, lockfiles, decisions CLAUDE.md lists as settled, and
anything <the linters and checks in scripts/verify.sh> already enforce.
