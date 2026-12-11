; Exact source pin for reusable code from juv4uk/wsm-lazarus.
; This is a source/provenance pin, not a semantic authority.
(
  (schema . 1)
  (repository . "https://github.com/juv4uk/wsm-lazarus.git")
  (path . "external/wsm-lazarus")
  (commit . "39c2943b4ccde48aa0ff8af493871a63d33fe732")
  (observed-branch . "main")
  (observed-commit-date . "2026-12-02")
  (license . "ВОЛЬНІСТЬ")
  (purpose . "reusable implementation, tests, and tooling source")
  (nested-sens-pin . "2c498b35af53c085450eac6f51b87facf7f9aa47")
  (nested-mccarthy-eval-pin . "1ae9745b66a1439c1929b0d9038c680567118a58")
  ; Direct inspection of this SENS commit finds contracts/language-contract-12.lisp
  ; with version 12.0, date 2026-10-25, status owner-ratified-active.
  ; The "9.0" figure belongs to wsm-lazarus' tier-1 corpus baseline, NOT to
  ; this SENS commit; never attach an older contract label to this SHA.
  (nested-sens-contract . "12.0")
  (nested-sens-contract-date . "2026-10-25")
  (nested-sens-contract-status . "owner-ratified-active")
  (nested-sens-authority . "not-authoritative-for-wsm-os-lisp-contract-12.0")
)
