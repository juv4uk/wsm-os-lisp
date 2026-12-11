# Archive Scanner / Сканер Архіву

## Purpose / Призначення

The read-only Archive Scanner inventories repository debt. The Archive Scanner workflow runs focused parser tests, scans tracked files and uploads a JSON report, raw log and SHA-256 digests.

## Test execution evidence / Доказ фактичного запуску тестів

A test is classified as :verified-workflow-run only when its exact path is present in a parsed GitHub Actions run command or a narrowly scoped unittest discovery rule. A path in on.push.paths, a YAML comment, echo, an existence/PATH probe or a helper's textual contents is not execution evidence. Indirect invocation remains :unverified unless independently proven.

Supported wrappers are deliberately narrow: simple environment assignments with env, bounded timeout forms, option-free sudo, command and exec. Unsupported options remain :unverified.

## env -S / --split-string boundary

The scanner tokenizes only a conservative quoted split-string operand with Python shlex; it never evaluates shell code. The command and candidate script path must both occur inside that operand. Arguments following the split-string operand are not used as evidence that a test script was launched.

Split operands containing shell expansion or operator characters ($, backticks, semicolons, pipes, redirections or parentheses) fail closed. Malformed quoting, empty operands and assignment-only operands also produce no execution witness. Quoted literal paths containing spaces remain eligible.

This is intentionally conservative: a valid but unsupported shell expression may be reported as :unverified; it must never be promoted based on an inferred expansion or unrelated argument.

## Other scanner findings / Інші сигнали

Missing documentation-name matches and test-wiring candidates are heuristics, not proof of defects. They remain :unverified until a human verifies the source/documentation or the executed command chain. Pin checks prove only local correspondence between .gitmodules, gitlinks and available manifests; upstream freshness remains :unverified. The scanner does not modify source files or pins.

## Evidence

The Archive Scanner workflow uploads evidence/archive-scan.json, the raw evidence/archive-scan.log, the report digest and the raw-log digest. RESULT: PASS means the scanner's declared checks passed; it is not a claim of complete semantic or documentation coverage.
