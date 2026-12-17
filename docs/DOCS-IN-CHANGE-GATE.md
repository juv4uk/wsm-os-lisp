# Same-commit documentation gate

The repository checks each commit independently: a real content change under
`src/` or `scripts/` must include documentation in that same commit, unless
that commit itself carries a non-empty `DOCS-NOT-REQUIRED:` reason. A later
documentation-only commit does not excuse an earlier code-only commit.

A pure executable-permission transition is Git metadata, not a content change.
The gate excludes only regular-file mode transitions `100644 ↔ 100755` when
the old and new Git blob IDs are identical. It does not exclude file content
edits, additions or deletions, symlink or submodule changes, or a commit that
combines a chmod with source edits. Those remain subject to the ordinary
same-commit documentation rule.

Regression coverage lives in `scripts/test-docs-in-change.sh`; the production
check is `scripts/check-docs-in-change.sh`. The diagnostic prints paths with
`printf`, so commit subjects containing `#` or other sed delimiters cannot
break error reporting.
