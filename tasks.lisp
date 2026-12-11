; tasks.lisp — durable compiler-first implementation plan for wsm-os.
; `done . t` is added only after pushed implementation and evidence exist.

((kind . tasks-my)
 (runner-swarm-workplan . (
    (:agent A1 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A1.sh" :expected "PASS|FAIL" :artifact "evidence/A1.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A2 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A2.sh" :expected "PASS|FAIL" :artifact "evidence/A2.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A3 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A3.sh" :expected "PASS|FAIL" :artifact "evidence/A3.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A4 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A4.sh" :expected "PASS|FAIL" :artifact "evidence/A4.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A5 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A5.sh" :expected "PASS|FAIL" :artifact "evidence/A5.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A6 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A6.sh" :expected "PASS|FAIL" :artifact "evidence/A6.digest" :run_id nil :sha256 nil :status :planned)
   (:agent A6 :step 2 :workflow ".github/workflows/fpc-archive-identity.yml" :script "scripts/probe-fpc-archive-identity.sh" :expected "PASS|FAIL" :artifact "evidence/A6-archive-identity.digest" :run-id 48886116863 :job-id 150340253651 :digest "3b5bbda3af160f15403cb6c0937877eb60c143abd5674f51371c88e14d117793" :artifact-zip-sha256 "4258c172e9999e80a8e8cfeee4177656e7e299c1360b52406ae93bb9ceb51792" :artifact-id 16574622467 :gate "FAIL" :result-line "RESULT: FAIL scripts/probe-fpc-archive-identity.sh: line 53: copy_SHA256: unbound variable" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886116863" :scope "probe-shell-bug-before-archive-identity-check")
   (:agent A6 :step 3 :workflow ".github/workflows/fpc-embedded-probe.yml" :script "scripts/probe-fpc-embedded.sh" :expected "RESULT: PASS|FAIL|ERROR" :artifact "fpc-embedded-probe-476343bbfd11c7e0cec862df4d455e423564ec88" :run_id 48886286415 :run_event "push" :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886286415" :job_id 150340855013 :head_sha "476343bbfd11c7e0cec862df4d455e423564ec88" :artifact_id 16575155208 :artifact_zip_sha256 "b21536d7180eb4debeea051eab8b00bda7d1681fcc24f58ad87569eaa1e1d3ba" :gate "FAIL" :result-line "PROBE_FATAL=archive_checksum_mismatch; observed=b576c3bf7a61eb127ca1765dfc97ca50e06849e25f2387e97c1cf8a107062e86" :status :fail)
   (:agent A6 :step 4 :workflow ".github/workflows/fpc-archive-identity.yml" :script "scripts/probe-fpc-archive-identity.sh" :expected "PASS|FAIL|ERROR" :artifact "evidence/A6-archive-identity.digest" :run-id 48887385696 :job-id 150344670053 :digest "pending" :gate "QUEUED" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48887385696" :scope "retry-after-ARCHIVE_copy-variable-fix")
   (:agent A6 :step 5 :workflow ".github/workflows/fpc-archive-identity.yml" :script "scripts/probe-fpc-archive-identity.sh" :expected "RESULT: PASS|FAIL|ERROR" :artifact "evidence/A6-archive-identity.digest" :run-id 48886818402 :job-id 150342694979 :artifact-id 16575027023 :log-sha256 "a6cb9bf4146260ec98d8b071f6aeee3d8f0253c5873d16d4e21ec3fadee0034c" :artifact-zip-sha256 "82801fd408ad75eddaf9dc4a9cba6368c0d914bcc0bfc525eb77a37207f746f9" :manifest-sha256 "1569cf8b828536c7a61854f3bacbfd95e0f88494c74043201d7cd6b5695907f1" :published-source "b3851abdac1dc94b755f2b8a165dae56033bf9b3" :published-version "3.3.1-22600-gb3851abdac" :archive-sha256 "b576c3bf7a61eb127ca1765dfc97ca50e06849e25f2387e97c1cf8a107062e86" :gate "PASS" :result-line "RESULT: PASS" :scope "repeatable-archive-and-source-binary-identity-proved; previous pinned FPC compiler/archive does NOT match current published snapshot; pin unchanged" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886818402")
   (:agent A6 :step 6 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-fpc-current-snapshot-parity.sh" :expected "RESULT: PASS|FAIL|ERROR" :artifact "evidence/A6-current-snapshot-parity.digest" :run-id "pending" :digest "pending" :gate "PLANNED" :scope "three-repeat embedded Pascal value/OOM QEMU parity using independently verified current FPC snapshot b3851abdac1dc94b755f2b8a165dae56033bf9b3; old official pin remains unchanged")
    (:agent A7 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A7.sh" :expected "PASS|FAIL" :artifact "evidence/A7.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A8 :step 1 :workflow ".github/workflows/a8-policy-enforcement.yml" :script "scripts/check-policy-enforcement.py" :expected "PASS|FAIL" :artifact "A8-policy-enforcement-ce4c31a0dce30fcabb95885333eaa43735ac0e42" :run_id 48885752878 :sha256 "16bbb987225db0f065d910db9afa14d53ffbae755bbcc1d73df0164fa373f3b2" :status :pass)
    (:agent A8 :step 2 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48886431497 :sha256 "f2850a62d864a6cc6febedfaa820f5d65dfdaa4f7ecccb1371804b37017b5257" :artifact_id 16573218957 :artifact_zip_sha256 "b029a4cee8735e1bdfa8af2e1824e830d21fe185d7802e40ed70ba9c15fbbcaf" :status :pass)
    (:agent A8 :step 3 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888081430 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888081430" :head_sha "96644417b5c6e1c1bd6efcdf33aa240c1ad15e0a" :prior-run-ids ("48886908681" "48887070807" "48887202721" "48887512270" "48887621499" "48887733436" "48888081430") :local-marker-fixtures "18/18 PASS" :sha256 nil :status :blocked)
    (:agent A8 :step 4 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888426416 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888426416" :head_sha "708f05548731674bef0551931f774c80e64f449a" :prior-run-ids ("48888277628" "48888426416") :local-classification-assertions "8/8 PASS" :additional-regression "3/3 PASS" :sha256 nil :status :blocked)
    (:agent A8 :step 5 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888822413 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888822413" :head_sha "48a62397ff26b28a0aa5e1b19be183256d3a763e" :local-wiring-fixtures "5/5 PASS" :sha256 nil :status :in-progress)
    (:agent A9 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A9.sh" :expected "PASS|FAIL" :artifact "evidence/A9.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A9 :step 2 :workflow ".github/workflows/a9-gate-measurement.yml" :expected "PASS|FAIL" :artifact "evidence/A9-step2.digest" :run-id 48885701448 :job-id 150338795180 :digest "e43f0dee18f238cafc7a86bc8b4fa08b88eb0a8ef1cd5ca9d095c1a7a52c6f4b" :artifact-zip-sha256 "80a211bd314ea4e6f6e6857ae7a6f60dd6f6c0cccf1e0d08c382754c213119c5" :artifact-id 16573937065 :gate "FAIL" :result-line "RESULT: FAIL TASK-FORMAT-FAIL: unbalanced ')'" :scope "measurement-stopped-before-first-sample-by-ledger-parse" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48885701448")
    (:agent A9 :step 3 :workflow ".github/workflows/a9-task-format.yml" :script "scripts/check-task-format.py" :expected "PASS|FAIL" :artifact "evidence/A9-step3.digest" :run-id 48886238391 :job-id 150340681013 :digest "ded5e3fa5ff21dcb3089e8c90da82067fc40da5cbabdde5ba7470e5264613a8a" :artifact-zip-sha256 "b9e7506f6715f29248e5c98436f38cab1c76e578fc5dc6037459141f9a15283c" :artifact-id 16572888711 :gate "PASS" :result-line "RESULT: PASS" :scope "TASK-FORMAT-PASS: 9 formatted tasks, 55 declared legacy, 0 problems." :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886238391")
    (:agent A9 :step 4 :workflow ".github/workflows/a9-gate-measurement.yml" :expected "PASS|FAIL" :artifact "evidence/A9-step4.digest" :run-id 48886385672 :job-id 150341194442 :digest "b5b9a6ed73303c91f748098a03902682eea9fcb1f4745da9ef923300272eee68" :artifact-zip-sha256 "d5fb1b3df1572671c55ce13216fc2a15bf57a48aea4cdc7b5c32f09e8cce3031" :artifact-id 16573969629 :gate "PASS" :result-line "RESULT: PASS" :scope "20-runs-median-351ms-p90-357ms" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886385672")
    (:agent A10 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A10.sh" :expected "PASS|FAIL" :artifact "evidence/A10.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A11 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A11.sh" :expected "PASS|FAIL" :artifact "evidence/A11.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A12 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A12.sh" :expected "PASS|FAIL" :artifact "evidence/A12.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A12 :step 2 :workflow ".github/workflows/check-a12-generation.yml" :script "scripts/check-A12-generation.sh" :expected "PASS|FAIL" :artifact "evidence/A12-generation.raw.log" :run-id 48887385797 :job-id 150344670924 :digest "pending" :gate "QUEUED" :status "QUEUED" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48887385797")
    (:agent A13 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A13.sh" :expected "PASS|FAIL" :artifact "evidence/A13.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A14 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A14.sh" :expected "PASS|FAIL" :artifact "evidence/A14.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A15 :step 1 :workflow ".github/workflows/agent-swarm.yml" :script "scripts/check-A15.sh" :expected "PASS|FAIL" :artifact "evidence/A15.digest" :run_id nil :sha256 nil :status :planned)
    (:agent A15 :step 2 :workflow ".github/workflows/a15-two-witnesses.yml" :script "scripts/check-A15-graduation.py" :expected "PASS|FAIL" :artifact "evidence/A15-graduation.raw.log" :run-id 48887385683 :job-id 150344670102 :digest "pending" :gate "QUEUED" :status "QUEUED" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48887385683")
 ))
 (tasks .
  (
   ("A8-POLICY-ENFORCEMENT" .
    ((priority . 10.0)
     (level . lisp)
     (user-journey . ("оператор системних політик" "перед прийняттям зміни політики" "бачить перевірку enforcement, witness, gate та резервів механізмів" "невідповідність блокує gate із конкретним поясненням"))
     (evidence-plan . "Run scripts/check-policy-enforcement.py on GitHub Actions; retain its raw output, JSON input/log manifest, and SHA-256 digest in the run artifact.")
     (fail-safely . (("missing enforcement point" . "fail closed with the offending policy ID") ("missing refusal witness" . "fail closed; do not infer a witness") ("gate not wired into workflows" . "fail closed; add a separately evidenced workflow") ("runner/toolchain failure" . "classify as ERROR, retry once, then hand off")))
     (origin . wsm-os-lisp)
     (runner-workplan . (:agent A8 :step 1 :workflow ".github/workflows/a8-policy-enforcement.yml" :expected "PASS|FAIL" :artifact "A8-policy-enforcement-ce4c31a0dce30fcabb95885333eaa43735ac0e42" :run_id 48885752878 :run_event "push" :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48885752878" :job_id 150338978812 :artifact_id 16574256884 :sha256 "16bbb987225db0f065d910db9afa14d53ffbae755bbcc1d73df0164fa373f3b2" :manifest_sha256 "6e563cb2050eb924e777052206b0b4d0aedf3655fbaad66d4cdfd9b3ab9ee1be" :log_sha256 "98882756ccfcba21c955283b378d55ab9b0f779e328865f27a4751d25f4ab45f" :status :pass))
     (quest-result . (:agent A8 :quest "Політика без зубів" :run "48885752878" :digest "16bbb987225db0f065d910db9afa14d53ffbae755bbcc1d73df0164fa373f3b2" :manifest-sha256 "6e563cb2050eb924e777052206b0b4d0aedf3655fbaad66d4cdfd9b3ab9ee1be" :log-sha256 "98882756ccfcba21c955283b378d55ab9b0f779e328865f27a4751d25f4ab45f" :gate PASS :xp 1))
     (context . "2026-12-11 first hosted gate PASS: 16 proved policy records re-checked, 0 declared policy gate gaps, 5 ungated check scripts already listed as declared debt, 7/87 mechanism constants reserved-but-unemitted, arbiter 20.5% below 40% ceiling. This proves the A8 runner channel; it did not discover a policy record missing its enforcement/witness/gate.")
     (description . "A8 first quest: execute only the existing ADR-005 policy-enforcement checker on a hosted runner. Do not change policy claims or pins until the gate identifies a concrete missing enforcement/witness/gate.")))
   ("A8-ARCHIVE-SCANNER-MARKER-ACCURACY" .
    ((priority . 9.0)
     (level . lisp)
     (user-journey . ("maintainer" "triages the archive scanner output" "sees explicit TODO/FIXME comment markers without matches from ordinary prose, task metadata or the scanner's own implementation" "ambiguous prose stays unverified and does not inflate the debt inventory"))
     (evidence-plan . "Refine scripts/scan-archive.py marker recognition and rerun .github/workflows/archive-scanner.yml; retain its raw log, JSON report and SHA-256 artifact digest.")
     (fail-safely . (("marker parser misses comment markers" . "preserve the regression fixture and emit RESULT: FAIL") ("natural-language mention is classified as actionable TODO" . "correct the recognizer; do not create a project task from prose") ("scanner workflow fails" . "preserve raw log and classify runner errors separately")))
     (origin . wsm-os-lisp)
     (runner-workplan . (:agent A8 :step 3 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888081430 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888081430" :head_sha "96644417b5c6e1c1bd6efcdf33aa240c1ad15e0a" :prior-run-ids ("48886908681" "48887070807" "48887202721" "48887512270" "48887621499" "48887733436" "48888081430") :local-marker-fixtures "18/18 PASS" :sha256 nil :status :blocked))
     (status . :blocked)
     (blocker . (blocker :type B5 :evidence "48888081430 / job 150347106416: Actions run status=queued, job status=queued, steps=[], artifacts=[]; no job log exists because no runner step has started." :what-missing "A hosted GitHub Actions runner slot for the archive-scanner job; code-level marker regression fixtures independently pass 18/18." :next-if-unblocked "Observe the next Archive Scanner run through RESULT and record the uploaded report digest."))
     (description . "Tighten TODO marker detection to recognize explicit issue markers in comments or colon-form TODO labels, not plain-language references or scanner metadata.")))
   ("A8-ARCHIVE-SCANNER-LEGACY-TEST-DISPOSITION" .
    ((priority . 9.0)
     (level . lisp)
     (user-journey . ("maintainer" "reviews uncovered test candidates" "distinguishes active tests from explicitly archived legacy scripts using repository documentation" "historical tests are not falsely reported as missing CI gates"))
     (evidence-plan . "Parse explicit historical dispositions from docs/LEGACY-PRE-ADR004-SCRIPTS.md in scripts/scan-archive.py and run archive-scanner.yml with a regression fixture for test-repl-serial.py.")
     (fail-safely . (("legacy disposition row is malformed" . "keep the test as :unverified rather than hiding it") ("a live test is marked historical" . "fail the parser regression fixture") ("scanner workflow does not start" . "record runner queue B5 and preserve local fixture evidence")))
     (origin . wsm-os-lisp)
     (runner-workplan . (:agent A8 :step 4 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888426416 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888426416" :head_sha "708f05548731674bef0551931f774c80e64f449a" :prior-run-ids ("48888277628" "48888426416") :local-classification-assertions "8/8 PASS" :additional-regression "3/3 PASS" :sha256 nil :status :blocked))
     (status . :blocked)
     (blocker-reference . "B5 hosted Actions runner capacity, handed to A15 at run 48888081430; current job has not started.")
     (description . "Do not report scripts/test-repl-serial.py as uncovered: docs/LEGACY-PRE-ADR004-SCRIPTS.md line 36 explicitly classifies it as historical; encode this disposition in the archive scanner.")))
   ("A8-ARCHIVE-SCANNER-WORKFLOW-EXECUTION" .
    ((priority . 9.0)
     (level . lisp)
     (user-journey . ("maintainer" "triages test coverage candidates" "sees the difference between a test named in workflow path filters and a test actually invoked by a workflow run step" "a path-only trigger is not misreported as an executed test gate"))
     (evidence-plan . "Parse GitHub Actions run: blocks from .github/workflows/*.yml; classify direct test-path invocations as wired and paths appearing only in triggers as :unverified; preserve scanner report, raw log and digest.")
     (fail-safely . (("workflow YAML block cannot be parsed" . "keep the path as :unverified") ("test path occurs only under on.push.paths" . "do not classify it as executed") ("test is invoked indirectly by a helper script" . "leave :unverified unless the helper chain has a separate witness")))
     (origin . wsm-os-lisp)
     (runner-workplan . (:agent A8 :step 5 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888822413 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888822413" :head_sha "48a62397ff26b28a0aa5e1b19be183256d3a763e" :local-wiring-fixtures "5/5 PASS" :sha256 nil :status :in-progress))
     (status . :in-progress)
     (description . "Replace broad workflow-text substring matching with explicit run-step command references; do not treat paths filters, comments, or workflow metadata as test execution.")))
   ("A8-ARCHIVE-SCANNER" .
    ((priority . 9.0)
     (level . lisp)
     (user-journey . ("maintainer" "before selecting follow-up archive work" "receives an inventory of TODO markers, documentation candidates, gitlink pins and test wiring candidates" "pin inconsistencies are reported without mutating any pin"))
     (evidence-plan . "Run scripts/scan-archive.py in the isolated Archive Scanner workflow; retain the JSON inventory, raw log and SHA-256 digest in a run artifact.")
     (fail-safely . (("git inventory command fails" . "emit RESULT: FAIL and retain the raw error") ("gitlink and .gitmodules disagree" . "emit PIN-INTEGRITY-FAIL; never rewrite a pin") ("documentation or test wiring heuristic has no proof" . "label the candidate :unverified; do not promote it to a fact")))
     (origin . wsm-os-lisp)
     (runner-workplan . (:agent A8 :step 2 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48886431497 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886431497" :sha256 "f2850a62d864a6cc6febedfaa820f5d65dfdaa4f7ecccb1371804b37017b5257" :artifact_id 16573218957 :artifact_zip_sha256 "b029a4cee8735e1bdfa8af2e1824e830d21fe185d7802e40ed70ba9c15fbbcaf" :status :pass))
     (status . :pass)
     (quest-result . (:agent A8 :quest "Archive Scanner" :run "48886431497" :digest "b029a4cee8735e1bdfa8af2e1824e830d21fe185d7802e40ed70ba9c15fbbcaf" :report-sha256 "f2850a62d864a6cc6febedfaa820f5d65dfdaa4f7ecccb1371804b37017b5257" :gate PASS :xp 1))
     (description . "Repair the missing Archive Scanner with one read-only workflow gate and record the first reproducible archive inventory.")))
   ("LISP-MACHINE-HOSTED-STEP1-RUNNER-GATE" .
    ((priority . 10.0)
     (level . pascal)
     (user-journey . (owner))
     (evidence-plan . "Run the current hosted ULisp core Step 1 against the pinned FPC 3.3.1 runner toolchain and independent Python reference; preserve raw log plus JSON manifest and SHA-256 digest under evidence/.")
     (fail-safely . ("FPC download/toolchain failure is a runner error, not a semantic PASS." "Pascal compile or core test failure must emit RESULT: FAIL and preserve the failing command/log." "Python reference failure must block the gate; never regenerate expected behavior from the Pascal output."))
     (origin . wsm-os-lisp)
     (runner-workplan . (:agent A2 :step 1 :workflow ".github/workflows/check-ulisp-hosted-step1.yml" :expected "PASS|FAIL" :artifact "evidence/ulisp-hosted-step1.digest" :status :pass :run_id 48882997298 :run_event "push" :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48882997298" :artifact_id 16573455388 :manifest_sha256 "0b73e446bb4cae54fc573ec514508e254410e998df1ea4df42fa4812fd3360c1" :artifact_zip_sha256 "05cb827d7d4be7359e0aac3a37a9612b40f152b9dbab68258713eab9bcee28dc"))
     (description . "Establish an isolated, manually dispatchable and push-triggered Actions witness for the hosted ULisp Step 1 core only. This does not claim SENS artifact integration, UEFI parity, GUI completion or physical boot.")))
   ("BILINGUAL-DOCUMENTATION-AUDIT" .
    ((priority . 9.0)
     (capabilities . (documentation translation audit policy))
     (origin . ecosystem)
     (context . "2026-09-08 audit (ecosystem/memory/LANGUAGE-DEBT-REGISTRY-2026-09-08.md): README.md (183 lines, 63 Ukrainian) opens with an English '> [!IMPORTANT]' block and 'Goal' section; Ukrainian appears only later, added-after pattern, not first-class per language-policy.wsm's human-facing-order.")
     (description . "Enforce the DOCUMENTATION LANGUAGE / МОВА ДОКУМЕНТАЦІЇ policy. Every human-authored markdown file (README, memory, plans, architecture, research) MUST have a substantive Ukrainian translation. Identify English-only documents and translate them. Do not translate machine identifiers or immutable historical records. Ensure every new or edited markdown document is bilingual.")))

("WSM-OS-TARGET-ABI-M0" .
    ((priority . 10.0)
     (done . t)
     (capabilities . (architecture x86_64 assembly compiler contract proof))
     (depends-on . ())
     (origin . wsm-os-lisp)
     (description . "Define the machine-readable wsm-os x86_64 target ABI before any emitter uses numeric constants: little-endian 64-bit values; nil/true/fixnum/symbol/cons tags; ownership, alignment and heap pointer rules; System V AMD64 integer calling convention; versioned wsm_cons/wsm_car/wsm_cdr/wsm_eq/wsm_atom/wsm_fail imports; canonical result and structured failure records. Pin my-lisp/CML SHAs and the first (cons (quote A) (quote B)) oracle fixture. Add parser/validation tests for the contract. Do not import Rust Value/NanBox layout as authority.")
     (context . "completed 2026-08-29 by wsl-viveka-1 under direct owner assignment after swarm claim quorum was unavailable: fe168eb pushed. Dependency-free no_std wsm-os-target crate is the numeric source of truth; generated target-contract.wsm is byte-exact tested; 5/5 ABI tests, cargo check --lib, cargo fmt and my-lisp lint pass. CI added.")))

   ("WSM-OS-CML-X86-FREESTANDING-M1" .
    ((priority . 10.0)
     (done . t)
     (capabilities . (cml compiler rust x86_64 assembly lowering testing proof))
     (depends-on . (WSM-OS-TARGET-ABI-M0))
     (origin . wsm-os-lisp)
     (description . "Add the x86_64-freestanding GNU assembly backend to cml as a consumer of admitted shared Ir. Consume the wsm-os target contract, emit deterministic .s, and fail closed before partial output for unsupported nodes. First slice: the minimum Ir needed for the frozen cons/quoted-symbol fixture, then bounded Car/Cdr/Eq/Atom only with tests. Assemble the output and prove undefined symbols are restricted to the versioned wsm_* runtime ABI. No libc, OS, filesystem or silent C-backend fallback; do not claim full my-lisp 3.0.")
     (context . "completed 2026-08-29 by wsl-viveka-1 under direct owner assignment: CML commit 1f7142a pushed. Backend consumes pinned wsm-os-target fe168eb, preflights all IR before emission, supports literals/quote plus cons/car/cdr/eq/atom, and emits deterministic SysV AMD64 GNU assembly without libc or fallback. Real assembler/nm tests 5/5 pass, library tests 5/5 pass, GitHub Actions run 33244954299 SUCCESS.")))

   ("WSM-OS-HOST-RUNTIME-PARITY-M2" .
    ((priority . 9.0)
     (done . t)
     (capabilities . (rust x86_64 assembly runtime testing my-lisp proof))
     (depends-on . (WSM-OS-CML-X86-FREESTANDING-M1))
     (origin . wsm-os-lisp)
     (description . "Implement the shared freestanding wsm_* runtime core and a bounded hosted harness around the exact M1 object: tagged value encode/decode, interned fixture symbols, cons heap, deterministic bump allocation and structured OOM/type failure. Keep host startup/output outside the runtime core. Execute the frozen expression and require canonical result/error parity with pinned my-lisp. Hosted parity is not bare-metal evidence.")
     (context . "completed 2026-08-29 by Antigravity under direct owner assignment: 1750000 pushed.")))

   ("WSM-OS-BOOT-SUBSTRATE-DECISION-M3A" .
    ((priority . 8.0)
     (done . nil)
     (superseded . t)
     (superseded-by . (WSM-OS-BOOT-SUBSTRATE-REALIGN-M3A1))
     (superseded-reason . "Superseded 2026-08-29 by owner-directed M3A1: the ratified UEFI/bootloader v0.11 decision was implemented directly as WSM-OS-BOOT-SUBSTRATE-REALIGN-M3A1 (commit a5797f5) rather than as a standalone substrate survey. The decision task's acceptance was absorbed by that execution; leaving it done=nil with a done successor broke the DAG (issue #30).")
     (capabilities . (research rust x86_64 uefi licensing architecture))
     (depends-on . (WSM-OS-TARGET-ABI-M0))
     (origin . wsm-os-lisp)
     (description . "Choose the smallest maintained x86_64 UEFI/QEMU boot substrate for the observed Gigabyte H170-Gaming 3 target and WSL/GitHub build environments. Verify exact license/NOTICE obligations, Rust target/tool requirements, deterministic serial test path and test-only QEMU exit. Compare candidates from primary docs; do not add a dependency until the decision is recorded and license-cleared.")))

   ("WSM-OS-BOOT-TOOLCHAIN-M3B" .
    ((priority . 8.0)
     (done . nil)
     (superseded . t)
     (superseded-by . (WSM-OS-BOOT-TOOLCHAIN-PIN-M3B1))
     (superseded-reason . "Superseded 2026-08-29 by M3B1: the toolchain provisioning intent became the exact reproducible pin (rust-toolchain.toml nightly-2026-07-27, bootloader/bootloader_api 0.11.17) executed by WSM-OS-BOOT-TOOLCHAIN-PIN-M3B1. The loose survey wording was folded into the pinned-evidence task; leaving it done=nil with a done successor broke the DAG (issue #30).")
     (capabilities . (guix rust qemu x86_64 build ci testing))
     (depends-on . (WSM-OS-BOOT-SUBSTRATE-DECISION-M3A))
     (origin . wsm-os-lisp)
     (description . "Provision the minimum reproducible toolchain selected by M3A: pinned Rust bare-metal target/components, QEMU and required linker/image tools through the repo manifest/CI. Prove clean tool discovery and a bounded no-op image build. Do not install broad toolchains or write physical devices.")))

   ("WSM-OS-BOOT-SUBSTRATE-REALIGN-M3A1" .
    ((priority . 10.0)
     (capabilities . (research rust x86_64 uefi qemu architecture testing proof))
     (depends-on . (WSM-OS-BOOT-SUBSTRATE-DECISION-M3A))
     (origin . wsm-os-lisp)
     (done . t)
     (description . "Reconcile ADR-002 with the executable boot path. The ADR selects maintained bootloader v0.11 and UEFI, while the current code resolves bootloader 0.9.x and cargo bootimage. Choose and implement one honest path; if the ratified UEFI decision remains, migrate to the v0.11 bootloader_api/builder flow and remove legacy bootimage assumptions. Exact dependency, lockfile, image format, build command, QEMU firmware and CI evidence must agree. Do not call a legacy BIOS bootimage UEFI evidence.")
     (context . "completed 2026-08-29 under direct owner assignment: a5797f5 replaces the temporary legacy-only 755e0e9 resolution with bootloader_api/UefiBoot 0.11.17, an explicit UEFI image-builder and no bootimage runner. Local 2,162,688-byte UEFI image created; GitHub Actions 33257753471 SUCCESS after formatting follow-up 64ba9df.")))

   ("WSM-OS-BOOT-TOOLCHAIN-PIN-M3B1" .
    ((priority . 9.5)
     (done . t)
     (capabilities . (guix rust qemu x86_64 build ci testing proof))
     (depends-on . (WSM-OS-BOOT-SUBSTRATE-REALIGN-M3A1))
     (origin . wsm-os-lisp)
     (description . "Make the selected boot toolchain reproducible rather than merely working on latest nightly. Pin the exact Rust nightly/components and every image-builder or bootimage tool actually used; record QEMU/firmware discovery and bounded build commands in repo configuration and CI. Completion requires a clean build from the declared pins and a pushed CI run; moving nightly or an undeclared global cargo tool is not pinned evidence.")
     (context . "completed 2026-08-29: rust-toolchain.toml pins nightly-2026-07-27, rust-src, llvm-tools-preview and x86_64-unknown-none; Cargo pins bootloader/bootloader_api 0.11.17. Moving nightly wcslen failure is documented. GitHub Actions 33257753471 built the kernel and non-empty UEFI image successfully.")))

   ("WSM-OS-M2-ORACLE-EVIDENCE-REALIGN" .
    ((priority . 9.5)
     (capabilities . (my-lisp cml rust runtime testing provenance proof))
     (depends-on . (WSM-OS-HOST-RUNTIME-PARITY-M2))
     (origin . wsm-os-lisp)
     (done . (t . "Resolved via independent pinned oracle evidence: contracts/my-lisp/compiler-corpus.lock.my pins juv4uk/my-lisp rev 4a5dba0d (issue 67, ordinals (1 2 8)); scripts/check-shared-oracle-corpus.sh and check-shared-oracle-provenance.sh consume it and run in CI with the frozen WSM-OS fixture through shared and QEMU paths; artifacts/oracle-transcript.txt witnesses canonical (A . B) parity. target-contract CML_SHA reconciled via Cargo.lock cml pin to 8fd01347. See issue #30 reconciliation 2026-09-13."))
     (description . "Replace the self-referential M2 expected-string witness with independent pinned oracle evidence. Run the frozen fixture through the declared my-lisp revision, store or reproducibly generate the canonical value/error transcript and digest, and compare hosted runtime output to that artifact. Reconcile target-contract CML_SHA with the actual CML revision used to generate/link the object. A hardcoded shared expected constant alone is contract conformance, not oracle parity.")))

   ("WSM-OS-M2-RUNTIME-IMPORT-ALLOWLIST" .
    ((priority . 9.0)
     (capabilities . (rust x86_64 assembly runtime testing proof))
     (depends-on . (WSM-OS-HOST-RUNTIME-PARITY-M2))
     (origin . wsm-os-lisp)
     (done . t)
     (context . "verified 2026-08-29: demangled exact allowlist passes locally and in GitHub Actions run 33266814494; raw Rust crate hashes are intentionally excluded from the stable boundary. Corrective commits c7b8536 and 5986e67.")
     (description . "Replace the hosted-runtime blacklist grep with an exact undefined-symbol allowlist at the freestanding link boundary. Inspect the final bare runtime object/archive with nm or llvm-nm; permit only explicitly documented compiler/runtime support symbols and versioned wsm_* ABI imports as appropriate, and fail on every other undefined symbol. Prove that calloc/realloc/write/open/socket/pthread/__libc-style leaks cannot pass merely because they were absent from the old blacklist.")))

   ("WSM-OS-SERIAL-BOOT-WITNESS-M3C" .
    ((priority . 9.0)
     (done . t)
     (capabilities . (rust x86_64 uefi qemu serial testing ci proof))
     (depends-on . (WSM-OS-BOOT-TOOLCHAIN-PIN-M3B1))
     (origin . wsm-os-lisp)
     (description . "Create the minimal freestanding boot image with entry point, panic path and serial writer. Under a bounded QEMU run emit exactly WSM-OS BOOT schema=1 arch=x86_64 status=ok and exit through the selected test mechanism. CI must distinguish success, panic and timeout. QEMU evidence only; no physical-disk or hardware write.")
     (context . "verified 2026-08-29: COM1 serial writer emitted the exact final BOOT witness under bounded QEMU/UEFI; panic and timeout remain distinct exits. GitHub Actions run 33266814494 passed. Implementation da3be30; corrective commits c7b8536, 6cc1f35, 5986e67.")))

   ("WSM-OS-FIRST-QEMU-PARITY-M4" .
    ((priority . 10.0)
     (done . t)
     (capabilities . (cml my-lisp x86_64 assembly rust qemu integration testing proof))
     (depends-on . (WSM-OS-HOST-RUNTIME-PARITY-M2 WSM-OS-M2-ORACLE-EVIDENCE-REALIGN WSM-OS-SERIAL-BOOT-WITNESS-M3C))
     (origin . wsm-os-lisp)
     (description . "Link the exact CML-generated M1 object and M2 runtime into the M3 image, boot in QEMU, and emit WSM-OS RESULT schema=1 value=(A . B) status=ok. Commit source fixture, oracle output, contract SHAs, generated-artifact digest and serial transcript together. Compare canonical value and failure class, not only exit status. Mark QEMU-BOOT-PARITY, never physical-hardware parity.")
     (context . "verified 2026-08-30: exact committed fixture.o (sha256 c116f6d8b42c91ad176239642ccd0b8965a276d13e86a09767058c4b2fde8293) linked into the freestanding kernel with the M2 runtime. Local Guix QEMU 10.2.1 and GitHub Actions run 33280152276 emitted the committed BOOT+RESULT transcript and exited through the structured success path. Implementation 84ccad4. Evidence class QEMU-BOOT-PARITY only; no physical-hardware claim.")))

   ("WSM-OS-M4-COMPILER-ARTIFACT-BUNDLE" .
    ((priority . 9.5)
     (done . t)
     (capabilities . (cml compiler x86_64 assembly reproducibility testing proof))
     (depends-on . (WSM-OS-CML-X86-FREESTANDING-M1 WSM-OS-HOST-RUNTIME-PARITY-M2))
     (origin . wsm-os-lisp)
     (description . "Prepare the compiler-owned half of M4 without touching boot/runtime: one deterministic command must compile the frozen WSM fixture through pinned CML into GNU assembly and an object, then emit a manifest containing source digest, CML SHA, target-contract SHA, object digest, exported entry symbol and exact undefined wsm_* imports. Run twice and require byte-identical assembly/object/manifest; fail closed on any extra import. Commit the small fixture bundle or a reproducible generator as decided by existing artifact policy. Do not add language features or claim QEMU parity.")))

   ("WSM-OS-CML-X86-FIXNUM-BRANCH-M5A" .
     ((priority . 7.9)
      (done . t)
      (capabilities . (my-lisp cml x86_64 arithmetic cond qemu testing proof))
      (depends-on . (WSM-OS-FIRST-QEMU-PARITY-M4))
      (origin . wsm-os-lisp)
      (description . "Extend the x86_64 freestanding backend by exactly one conformance slice: ABI-range fixnum literals, atomic eq, and cond branching on canonical NIL only. Add target preflight, host-link parity and QEMU parity fixtures against the pinned my-lisp oracle. Unsupported arithmetic and closures must remain named compile errors; no silent fallback.")
      (context . "compiler implementation a52b690 in pinned CML 7424690. FORENSIC DRIFT RESOLVED 2026-09-05: serial dump proved result=0x000001000000ec20 car=0x0000000000000143 (fixnum 40) cdr=0xfffffffffffffffc (Symbol(SYMBOL_ID_MAX), CANONICAL_T). QEMU kernel validator was previously expecting legacy Tag::True primitive; aligned with 2026-09-02 canonical Symbol(t) sentinel. Rebuilt UEFI image executed under QEMU and emitted 'WSM-OS RESULT schema=1 value=(40 . t) status=ok'.")))

   ("WSM-OS-CML-X86-ARITHMETIC-M5B" .
    ((priority . 7.0)
     (done . t)
     (capabilities . (cml compiler x86_64 assembly arithmetic conformance testing proof))
     (depends-on . (WSM-OS-CML-X86-FIXNUM-BRANCH-M5A))
     (origin . wsm-os-lisp)
     (description . "Add the next isolated x86_64 conformance slice: checked fixnum addition and subtraction with exact overflow mapped to the ratified runtime error boundary. Differentially verify boundary values against pinned my-lisp in hosted and QEMU paths. Do not add multiplication, closures, GC, or widen the numeric model in the same change.")
     (context . "compiler implementation b526cd6 is contained in pinned CML 7424690, but this task remains open until boundary/error behavior has independent hosted+QEMU oracle evidence.")))

   ("WSM-OS-CML-TAIL-CALL-PROOF-M5C" .
    ((priority . 8.5)
     (done . t)
     (capabilities . (cml compiler x86_64 assembly tail-calls conformance testing proof))
     (depends-on . (WSM-OS-CML-X86-FIXNUM-BRANCH-M5A))
     (origin . wsm-os-lisp)
     (description . "Preserve tail position as explicit admitted CML metadata and prove target-level stack safety before general closures. Implement exactly one first-order self-tail-call path whose x86 lowering restores/reuses the current frame and jumps rather than accumulating native calls. Differentially run the pinned 100,000-deep tail-recursion obligation through my-lisp, hosted generated x86 and QEMU; record bounded stack evidence. Non-tail calls, mutual recursion, closures and continuations remain separately unsupported unless explicitly added.")
     (context . "completed 2026-09-13 per commit 910b765: a separate isolated 100,000-deep recursive tail-call fixture (artifacts/m5c-tail-call-fixture.wsm) was committed without replacing the frozen M4 witness. Compiler implementation dd5382f is contained in pinned CML 7424690. Hosted and QEMU both emitted canonical value=t; QEMU serial transcript proves constant native stack depth at 100k depth without frame accumulation.")))

   ("WSM-OS-DEFINITION-CAPSULE-M5D" .
    ((priority . 7.8)
     (done . t)
     (capabilities . (cml compiler metadata reproducibility debugging proof))
     (depends-on . (WSM-OS-FIRST-QEMU-PARITY-M4 WSM-OS-M4-COMPILER-ARTIFACT-BUNDLE))
     (origin . wsm-os-lisp)
     (description . "Turn the deterministic M4 artifact manifest into one versioned definition capsule: stable definition ID, source digest and source map, contract revisions, generator/toolchain identity, code range/entry, literal and symbol table digests, callers/dependencies, exact imports and object/assembly digests with explicit algorithms. Regenerate twice and require byte-identical output; compare committed fixture.s, fixture.o and manifest/capsule sections fail-closed; prove the hosted-generated assembly and kernel-linked object identify the same definition. This is inspectable metadata only: do not implement hot replacement, a loader or a world image in the same task.")
     (context . "verified 2026-08-30: definition capsule v1 implemented in 0435cb9; cross-Binutils non-semantic ELF note drift exposed by CI run 33280964422 and fixed fail-closed by object canonicalization 5a9dc7e. GitHub Actions run 33281082120 GREEN: double regeneration, byte-identical committed source/assembly/object/manifest/capsule, recomputed section validation, deliberate mismatch rejection, QEMU parity and workspace tests. Stable definition ID sha256:0a998b9cc9975d82acea6919a93715e21e4ec13ff0d9ee6ae320c6458594ed21. Metadata only; no loader/hot replacement/world-image claim.")))

   ("WSM-OS-SEMANTIC-TRACE-M5E" .
    ((priority . 7.6)
     (capabilities . (my-lisp cml x86_64 qemu fpga protocol conformance debugging proof))
     (depends-on . (WSM-OS-DEFINITION-CAPSULE-M5D WSM-OS-CML-TAIL-CALL-PROOF-M5C))
     (origin . wsm-os-lisp)
     (description . "Define and prove a bounded versioned semantic trace shared by my-lisp oracle, hosted generated x86 and QEMU, with an explicitly deferred fpga-lisp consumer. Minimum events: enter-definition, primitive-call, allocate logical-cell-id, branch, return and fail. Compare stable definition/object IDs and canonical values, never raw addresses, wall time or target instructions. Add one divergence fixture proving the checker reports the first semantic mismatch; a longer trace is execution evidence, not stronger truth authority.")))

   ("WSM-OS-IMMUTABLE-LITERAL-SPACE-DECISION-M5F" .
    ((priority . 6.8)
     (capabilities . (architecture cml x86_64 memory image contract proof))
     (depends-on . (WSM-OS-DEFINITION-CAPSULE-M5D))
     (origin . wsm-os-lisp)
     (description . "Decide whether quoted immutable cons graphs may live in a relocatable read-only image section instead of consuming the mutable bump heap at boot. Reconcile the proposal with the current ABI rule that every cons pointer is owned by the active heap; specify pointer validation, object identity, relocation, printer traversal and future GC interaction. Benchmark boot allocation on representative quoted fixtures. No backend may emit read-only cons pointers until the target contract is explicitly ratified and negative ownership tests exist.")))

   ("WSM-OS-STRUCTURED-CONDITION-RECORD-M5G" .
    ((priority . 6.5)
     (capabilities . (runtime errors debugging architecture contract testing))
     (depends-on . (WSM-OS-DEFINITION-CAPSULE-M5D))
     (origin . wsm-os-lisp)
     (done . (t . "Implemented and witnessed: structured condition reporting shipped inside the serial REPL (WSM-OS-SERIAL-REPL-M5H, verified 2026-09-05). The freestanding REPL emits 'WSM-OS CONDITION schema=1 kind=...' records for type errors and overflow on the QEMU COM1 transcript (artifacts/m5h-repl-fixture-qemu-serial-transcript.txt); d1-pci-config-bounds fixture additionally witnesses kind=ABI condition serialization. Non-resumable boundary retained: wsm_fail remains a noreturn ABI; no continuation/restart claims. See issue #30 reconciliation 2026-09-13."))
     (description . "Extend the opaque RuntimeContext with a versioned structured condition record while retaining the small noreturn wsm_fail(context, code) boot ABI. Record operation, offending values, definition/source identity and explicit restart-capability IDs; prove deterministic hosted/QEMU serialization for type and OOM failures. Do not claim resumable conditions, capture native continuations or implement arbitrary restart jumps in this task.")))

   ("WSM-OS-BLOCK-MECHANISM-F5" .
    ((priority . 8.6)
     (done . t)
     (capabilities . (rust storage filesystem bounded-io checksum fault-injection testing))
     (origin . wsm-os-lisp)
     (context . "Completed 2026-09-07: wsm-os-block crate with 15 unit tests passing — round_trip_and_flush, identical_writes_have_identical_images, write_failure_is_explicit_and_not_silently_ignored, truncated_block_is_rejected_as_io_shape_failure, unwritten_and_corrupt_blocks_are_distinct, malformed_header_is_rejected_before_payload_interpretation and more. Opaque fixed-size file-backed blocks, versioned 16-byte header, FNV-1a integrity checksum, explicit flush, bounds and corruption errors.")
     (depends-on . (WSM-OS-FIRST-QEMU-PARITY-M4))
     (description . "Prove a standalone bounded byte medium before WSM-OS FS integration: geometry/index bounds, payload limits, short/truncated I/O, header corruption, checksum mismatch, flush/error propagation and deterministic image. Keep persistent references separate from runtime pointers and defer target string/name ABI.")))

   ("WSM-OS-FS-MACHINE-WITNESS-F6" .
    ((priority . 7.2)
     (done . t)
     (capabilities . (wsm-os filesystem runtime cml qemu evidence))
     (depends-on . (WSM-OS-BLOCK-MECHANISM-F5 WSM-OS-CONFORMANCE-LADDER-M5))
     (origin . wsm-os-lisp)
     (context . "First bounded machine fixture implemented 2026-08-31; verified live 2026-09-05 via scripts/rebuild-and-run-fs-qemu.sh: WSM_FIXTURE=fs-fixture embeds canonical F6 stream, materializes (hello world) in cons heap, and emits QEMU serial witness WSM-OS FS schema=1 format=wsm-fs-records value=(hello world) status=ok. This is read-only machine evidence.")
   (description . "After independent block evidence, add one read-only data-only FS witness to hosted/QEMU: materialize a bounded serialized value into the cons heap, print its canonical observation, and compare with pinned my-lisp FS oracle. Do not persist runtime pointers, execute stored bytes, or claim durable filesystem semantics.")))

   ("WSM-OS-FS-VIRTUAL-DISK-PERSISTENCE-Q6B" .
    ((priority . 8.8)
     (capabilities . (wsm-os qemu block-device storage persistence evidence))
     (depends-on . (WSM-OS-FS-MACHINE-WITNESS-F6 WSM-OS-BLOCK-MECHANISM-F5 WSM-OS-VIRTIO-BLK-DATA-IO-Q6B))
     (origin . wsm-os-lisp)
     (github-issue . 77)
     (context . "Milestone update 2026-10-08: #82 real virtio-blk block I/O is complete. #92 / 721bf004 proves same-disk clean-restart persistence on the Pure Lisp + x86-64 ASM target: Boot A writes+flushes one admitted 512-byte sector on a separate raw disk; Boot B is a distinct QEMU boot over the exact same medium and recovers identical bytes without mutating the image. Q6b raw-sector persistence is CONFIRMED. This task remains OPEN. Active child #95 owns the canonical framed envelope plus corruption/truncation negatives; after #95, the remaining work is F6 reconstruction/evaluation and SENS L0->L3 parity. FAT/RAM-disk remain optional projections; Q7 crash durability remains unclaimed." )
     (description . "Implement Q6b: attach a separate disposable QEMU raw disk, perform bounded guest read/write/flush through the current Lisp+ASM target, cleanly restart with the same disk, and validate header/checksum/payload after reopen. Record exact boot/data image, machine profile, payload and oracle provenance. Do not claim power-loss durability until Q7 crash evidence.")))

   ("WSM-OS-VIRTIO-BLK-GUEST-DRIVER-Q6B" .
    ((priority . 9.0)
     (done . t)
     (capabilities . (wsm cml no-std x86_64 qemu pci virtio block-device capability-abi))
     (depends-on . (WSM-OS-WSM-PCI-CONFIG-CAPABILITY-D1))
     (origin . wsm-os-lisp)
     (scope-correction . "DONE means the D2 discovery/MMIO COMMON_CFG STATUS-negotiation slice only. It never proved virtqueue setup, sector transfer, request completion or FLUSH. Those data-I/O obligations moved to WSM-OS-VIRTIO-BLK-DATA-IO-Q6B / GitHub #82.")
     (superseded-for-data-io-by . WSM-OS-VIRTIO-BLK-DATA-IO-Q6B)
     (context . "D2 milestone completed 2026-09-07: WSM virtio-blk MMIO status negotiation via bounded capability. Fixture d2-virtio-blk-status-fixture: WSM writes ACKNOWLEDGE (1) to common-cfg STATUS register (offset 20), reads back, eq-compares. Kernel walks PCI cap list to find common-cfg BAR and uses the provisioned physical-memory mapping fail-closed. This evidence is retained as the device-negotiation prerequisite, not as a complete block driver.")
     (description . "Historical D2 slice: discover virtio-blk, provision bounded PCI/MMIO capability and prove COMMON_CFG STATUS negotiation plus fail-closed mapping/bounds behavior. No claim of virtqueue or block payload transfer.")))

   ("WSM-OS-M2-DMA-ADDRESS-Q6B" .
    ((priority . 9.5)
     (done . t)
     (capabilities . (wsm-os x86_64 assembly qemu dma page-table virtqueue evidence))
     (depends-on . (WSM-OS-VIRTIO-BLK-GUEST-DRIVER-Q6B))
     (origin . wsm-os-lisp)
     (github-issue . 84)
     (context . "Completed 2026-10-08 in two bounded slices: #85 proved one page-aligned target-owned arena through a CR3 virtual->guest-physical walk while preserving all previous boot/MMIO gates; the v2 evidence slice records exact virtual/physical addresses only on a test-only WSM-M2 serial channel and proves fail-closed no-map, translation-failure, misalignment, zero-physical and noncontiguous mutations. Partial-page crossing and start+4095 u64 overflow are eliminated by the exact 4096-byte p2align12 construction. No raw DMA address enters SENS/WSM values or CML imports.")
     (description . "Prove one bounded guest-physical DMA arena for virtqueue descriptor/ring/request storage without assuming virt==phys. Fail closed on missing/invalid mapping, alignment, contiguity or arithmetic evidence. This task owns address proof only; #82 owns queue/data-I/O protocol.")))

   ("WSM-OS-VIRTIO-BLK-DATA-IO-Q6B" .
    ((priority . 9.4)
     (done . t)
     (capabilities . (wsm-os lisp x86_64 assembly qemu pci virtio block-device dma virtqueue bounded-io flush evidence))
     (depends-on . (WSM-OS-M2-DMA-ADDRESS-Q6B))
     (origin . wsm-os-lisp)
     (github-issue . 82)
     (context . "Completed 2026-10-08. #84 provides one exact 4096-byte guest-physical DMA arena. #88 / 88d24ce7 configured modern PCI NOTIFY_CFG and split-ring queue0 size 8. #89 / c45b50e3 proved real IN fresh sector0 -> OUT exact 512B payload -> negotiated FLUSH -> IN exact payload with finite used-ring completion, explicit VIRTIO_BLK_S_OK and independent host raw-sector digest. #90 / b7bd40b9 closed the fail-closed matrix for unsupported queue geometry, missing FLUSH, finite completion timeout and nonzero device status while preserving all prior gates. GitHub #82 is closed completed; clean-restart persistence belongs to #77.")
     (description . "Graduate the D2 MMIO/status witness into actual block data I/O: configure one virtqueue, submit one bounded IN/OUT request, observe device completion/status, prove same-boot read-after-write payload digest, and expose the operation through the WSM package boundary without leaking virtqueue mechanics into SENS Core. This is the concrete prerequisite for Q6b clean-restart persistence.")))

   ("WSM-OS-M3-TIMER-IRQ-SUBSTRATE" .
    ((priority . 8.9)
     (done . t)
     (capabilities . (wsm-os x86_64 assembly qemu pit pic idt interrupt scheduler evidence))
     (depends-on . (WSM-OS-FIRST-QEMU-PARITY-M4))
     (origin . wsm-os-lisp)
     (github-issue . 78)
     (context . "Completed 2026-10-08 in PR #98: the Pure Lisp + x86-64 ASM QEMU target installs one IDT gate for vector 32, remaps the legacy PIC, programs PIT channel0 mode3 divisor1193 (~1kHz), observes >=8 real bounded IRQ0 entries with explicit EOI, and passes a masked-IRQ0 fail-closed mutation. All pre-existing M0/M1/M2/PredicateBit gates remained GREEN. The logical slot alternation is timer evidence only; no task context switch or scheduler policy is claimed by this slice. Real saved-context/two-stack work belongs to #99.")
     (description . "Prove a bounded real timer interrupt source and acknowledged IRQ path on the current Pure Lisp + x86-64 ASM target before implementing task context save/restore. Timer/PIC/IDT mechanics are substrate facts and create no SENS/D2 meaning.")))

   ("WSM-OS-WSM-PCI-IDENTITY-D0" .
     ((priority . 9.2)
      (done . t)
      (capabilities . (wsm cml x86_64 qemu pci virtio evidence))
      (depends-on . (WSM-OS-CONSTITUTION-FIRST-CLASS-CLOSURE-RUNTIME))
      (origin . wsm-os-lisp)
      (context . "Completed locally 2026-09-01 (1b35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb27). FORENSIC DRIFT RESOLVED 2026-09-05: serial dump proved result=0xfffffffffffffffc (Symbol(SYMBOL_ID_MAX), CANONICAL_T). QEMU kernel validator was previously expecting legacy Tag::True primitive; aligned with 2026-09-02 canonical Symbol(t) sentinel. Rebuilt UEFI image executed under QEMU and emitted 'WSM-OS DRIVER schema=1 driver=virtio-blk stage=identity value=t execution=wsm status=ok'.")
      (description . "Prove the first driver-owned slice as ordinary WSM: recognize virtio-blk vendor/device identity, pass unchanged through the canonical oracle, CML, hosted runtime and QEMU, then record the next blocker as bounded pci-config-read16 capability input. This fixture proves WSM device logic only; it must not be reported as PCI access or a working block driver.")))

   ("WSM-OS-WSM-PCI-CONFIG-CAPABILITY-D1" .
     ((priority . 9.3)
      (done . t)
      (capabilities . (wsm cml wsm-os x86_64 qemu pci capability-abi evidence))
      (depends-on . (WSM-OS-WSM-PCI-IDENTITY-D0))
      (origin . wsm-os-lisp)
      (context . "Completed 2026-09-01. ABI v2 added opaque capability values. FORENSIC DRIFT RESOLVED 2026-09-05: QEMU kernel validator aligned with 2026-09-02 canonical Symbol(t) sentinel. Rebuilt UEFI image executed under QEMU and emitted 'WSM-OS DRIVER schema=1 driver=virtio-blk stage=pci-config value=t execution=wsm status=ok'; bounds fixture cleanly trapped with 'WSM-OS CONDITION schema=1 kind=ABI source=1346586883 value=14'.")
      (description . "Remove D0's first observed blocker: define an opaque, non-forgeable, bounded PCI configuration capability; admit a general pci-config-read16 operation through CML and the target ABI; provision the capability explicitly at boot; and let unchanged WSM read vendor/device values from QEMU before applying the D0 predicate. The substrate may execute the privileged config-cycle, but must not recognize virtio or choose driver policy. Prove bounds/error behavior and QEMU observation; do not add MMIO, DMA or virtqueue logic yet.")))

   ("WSM-OS-SERIAL-REPL-M5H" .
    ((priority . 8.7)
     (done . t)
     (capabilities . (wsm-os no-std serial repl cml qemu evidence))
     (depends-on . (WSM-OS-CONFORMANCE-LADDER-M5 WSM-OS-STRUCTURED-CONDITION-RECORD-M5G))
     (origin . wsm-os-lisp)
     (context . "VERIFIED 2026-09-05: Freestanding serial REPL implemented in crates/wsm-os-kernel/src/main.rs for the admitted machine subset (bounded line buffer, whitespace trim, commands h/q, fixnums, nil, canonical t, structured condition reporting for type errors/overflow). Rebuilt target/wsm-os-repl-uefi.img executed in QEMU via COM1 UART; interactive transcript captured in artifacts/m5h-repl-fixture-qemu-serial-transcript.txt. Boot witness remains non-interactive by default.")
     (description . "Implement a serial REPL fixture for the admitted machine subset: bounded input buffer, parse/evaluate one expression, print result or structured condition, explicit exit command, and QEMU transcript. Gate physical Live USB testing on this QEMU evidence; do not claim full my-lisp REPL parity.")))

   ("WSM-OS-CONFORMANCE-LADDER-M5" .
    ((priority . 7.0)
     (capabilities . (my-lisp cml x86_64 assembly conformance testing proof))
     (depends-on . (WSM-OS-FIRST-QEMU-PARITY-M4 WSM-OS-CML-TAIL-CALL-PROOF-M5C))
     (origin . wsm-os-lisp)
     (umbrella . t)
     (progress-note . "Umbrella task: the conformance ladder was decomposed into independent steps M5A (fixnum/branch, done), M5B (arithmetic, open), M5C (tail-call, done), M5D (definition capsule, done), M5E (semantic trace, open), M5F (immutable literal space, open), M5G (condition record, done), M5H (serial REPL, done). Umbrella stays open until M5B/M5E/M5F close. Feeder tasks F6 and M5H legitimately depend on the umbrella's completed steps; see issue #30 reconciliation 2026-09-13.")
     (description . "Expand conformance one obligation at a time: () truth/branch; fixnum and symbol identity; car/cdr/cons; nested canonical printing; named type/arity/OOM errors; one closure only after environment layout is ratified. Every fixture must match pinned my-lisp through CML admission, hosted runtime and QEMU. Do not broaden to keyboard/disk/network/GUI.")))

   ("WSM-OS-MYLISP-NOSTD-DECISION-M6" .
    ((priority . 6.0)
     (capabilities . (rust no-std my-lisp architecture testing evidence))
     (depends-on . (WSM-OS-FIRST-QEMU-PARITY-M4))
     (origin . wsm-os-lisp)
     (description . "After the AOT witness is green, run a bounded portability spike for my-lisp core: classify std imports, move eligible containers to alloc/core behind features, make time/stdin/global capability registry explicit platform services, and test no_std+alloc compilation separately. Decide with measured code size/complexity whether to retain AOT only or add an interactive interpreter. Do not rewrite the hosted core or claim Rc collects cycles.")))

   ("WSM-OS-COPYING-GC-M7" .
    ((priority . 5.0)
     (capabilities . (rust memory x86_64 garbage-collection architecture))
     (depends-on . (WSM-OS-CONFORMANCE-LADDER-M5 WSM-OS-SEMANTIC-TRACE-M5E WSM-OS-IMMUTABLE-LITERAL-SPACE-DECISION-M5F))
     (origin . wsm-os-lisp)
     (description . "Replace the initial bounded bump allocator with a semi-space copying collector. Leverage the fact that all cons cells are 16-bytes and tags perfectly distinguish pointers. Implement from-space/to-space swapping, root tracing from the WsmContext, and graph traversal. Do not implement generational or ephemeral GC. Maintain explicit OOM when both spaces are full.")))

   ("WSM-OS-STACK-BUFFER-M8" .
    ((priority . 5.0)
     (capabilities . (rust memory architecture runtime))
     (depends-on . (WSM-OS-HOST-RUNTIME-PARITY-M2))
     (origin . wsm-os-lisp)
     (description . "Implement the WSM call stack as a contiguous array of Word in the WsmContext (stack_start, stack_ptr, stack_end). Use this for execution frames instead of heap-allocating every frame. Keep it strictly as the third storage primitive alongside registers and the cons heap.")))

   ("WSM-OS-TINY-ISA-M9" .
    ((priority . 4.0)
     (capabilities . (cml compiler architecture interpreter))
     (depends-on . (WSM-OS-MYLISP-NOSTD-DECISION-M6))
     (origin . wsm-os-lisp)
     (description . "Design a tiny ~15-instruction WSM bytecode ISA (LOAD_CONST, LOAD_SYMBOL, CONS, CAR, CALL, BRANCH_FALSE, etc.). Add a second backend path to CML to emit this bytecode, and implement a tiny tag-dispatch interpreter in wsm-os. This provides a portable alternative to x86_64 AOT emission and sets the stage for fpga-lisp.")))

   ("WSM-OS-LIVE-IMAGE-M10" .
    ((priority . 3.0)
     (capabilities . (architecture repl operating-system runtime))
     (depends-on . (WSM-OS-CONFORMANCE-LADDER-M5))
     (origin . wsm-os-lisp)
     (description . "Evolve the system from a single AOT frozen expression toward a live Lisp environment. Implement a symbol/function binding table (where name identity remains separated from the symbol ID). Allow replacing function bindings at runtime and evaluating multiple forms sequentially, laying the groundwork for a persistent image.")))

   ("WSM-OS-CONSTITUTION-FIRST-CLASS-CLOSURE-RUNTIME" .
    ((priority . 9.9)
     (done . t)
     (capabilities . (wsm-os runtime x86_64 closures environments qemu conformance))
     (origin . wsm-os-lisp)
     (context . "Completed 2026-09-01 in ba899a7 on runtime foundation 4f5f727 and CML 1266c83. Closure tag 5 points only into a bounded 16-byte-aligned closure arena; image-local definition ID and owned WSM environment are bounds-checked; foreign/malformed pointers and OOM fail closed. Target/runtime 12/12 PASS, oracle=(A B), hosted=(A B), QEMU boot transcript=(A B) execution=escaping-closure; all artifact manifests/capsules verify against the pinned SHA.")
     (description . "Represent an escaping closure as a bounded target value carrying code identity plus captured environment; apply it after its defining call returns. Prove the unchanged fixture through my-lisp oracle, hosted generated code and QEMU. Do not copy Rust Value layout or add constitutional special cases.")))

   ("WSM-OS-CONSTITUTION-GLOBAL-ENV-MECHANISM" .
    ((priority . 9.75)
     (done . t)
     (capabilities . (wsm-os runtime globals definitions recursion qemu conformance))
     (origin . wsm-os-lisp)
     (github-issue . 110)
     (depends-on . (WSM-OS-CONSTITUTION-FIRST-CLASS-CLOSURE-RUNTIME))
     (description . "Target mechanism slice of the global environment: a bounded definition table (256 x 16-byte entries in .bss, name_id and value in separate fields) with wsm_def_bind / wsm_def_ref / wsm_def_count. Calls resolve the callee by name at call time, which is what mutual recursion needs before a linker exists. Proven in QEMU by three nucleus witnesses: ordinary+mutual recursion with live redefinition, unbound name as a SYMBOL condition (never NIL), and table exhaustion as a named OOM condition (never silent overwrite).")
     (context . "Completed 2026-11-26. RuntimeContext +72 def_base, +80 def_capacity (256), +88 def_len; def_arena 4096 bytes of .bss. Gate scripts/check-constitution-global-env.sh = 3/3 PASS on the unchanged UEFI/QEMU target: defs -> value=(sym5 . (sym6 . nil)), unbound -> kind=SYMBOL source=0 value=44, full -> kind=OOM source=0 value=0. The defs fixture also asserts wsm_def_count stays 2 after redefinition and reports an ABI condition on violation. check-runtime-symbols.sh stays clean and the M0/M1 baseline transcript is unchanged. SCOPE: fixtures are hand-written target assembly (fixture-provenance = hand-written-assembly); no CML emission, oracle or hosted parity; the table is not yet a GC root; bindings are not persisted in an image. Those obligations are WSM-OS-CONSTITUTION-GLOBAL-ENV-PARITY.")))

("WSM-OS-CONSTITUTION-GLOBAL-ENV-PARITY" .
    ((priority . 9.72)
     (capabilities . (wsm-os cml runtime globals definitions qemu conformance provenance))
     (origin . wsm-os-lisp)
     (github-issue . 111)
     (depends-on . (WSM-OS-CONSTITUTION-GLOBAL-ENV-MECHANISM))
     (description . "Take the three global-environment shapes through the admitted pipeline: CML emission from the .lisp projections, oracle parity on the positive program and both negatives, hosted parity, artifact manifest with cml_sha/assembly_digest/object_digest, and a definition capsule that carries the table state. Hand-written fixtures may remain only as explicitly labelled nucleus mechanism witnesses. No fixture may be silently skipped.")))

("WSM-OS-CONSTITUTION-GLOBAL-ENV-DEFS" .
    ((priority . 9.7)
     (capabilities . (wsm-os runtime globals definitions recursion qemu conformance))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-CONSTITUTION-GLOBAL-ENV-MECHANISM WSM-OS-CONSTITUTION-GLOBAL-ENV-PARITY))
     (description . "Add bounded global definition/function bindings and application needed by unchanged constitutional definitions, including ordinary and mutual recursion. Keep names separate from value identity and prove each new shape through oracle, hosted and QEMU.")))

   ("WSM-OS-GC-SAFEPOINT-CAPTURE" .
    ((priority . 9.65)
     (done . t)
     (capabilities . (wsm-os runtime memory garbage-collection roots qemu conformance))
     (origin . wsm-os-lisp)
     (github-issue . 71)
     (depends-on . ())
     (description . "Capture allocator-entry root state before the prologue clobbers the certified registers, and classify it against a registered root map keyed by (final_pc, allocator_kind). Three outcomes stay distinct: CERTIFIED, NOT-A-SAFEPOINT and INVALID; absence of metadata is never read as an empty certificate, and contradictory metadata fails closed with a GC-family ABI source code. No collector runs.")
     (context . "Completed 2026-11-26. wsm_gc_safepoint save area (48 bytes) written as the first instruction of wsm_cons and wsm_closure_new: return_pc, caller_rsp_at_call, entry rsi, entry rdx, allocator_kind, state, captures. wsm_gc_root_map_register installs a 16-byte-entry map (pc_offset, kind, rsi_root, rdx_root); offsets rather than absolute addresses, so a map survives any link layout. Gate scripts/check-gc-safepoint-capture.sh = 4/4 PASS: certified and absent both allocate normally with value=(sym1 . sym2); kind-mismatch -> kind=ABI source=1195573249 (0x47430001) value=55 (site offset 0x40-0x9, cross-checked with objdump); closure-rsi -> kind=ABI source=1195573250 (0x47430002) value=0. Baseline M0/M1 transcript unchanged, runtime stays host-import free. SCOPE: maps are hand-written in the fixtures (fixture-provenance = hand-written-assembly); consuming a real CML_GC_ROOT_MAP_V1 is #64; no mark, sweep, free list or stack scan.")))

   ("WSM-OS-FPC-TOOLCHAIN-PROBE" .
    ((priority . 9.95)
     (done . nil)
     (capabilities . (wsm-os pascal toolchain freestanding adr-006 qemu))
     (origin . wsm-os-lisp)
     (github-issue . 113)
     (level . pascal)
     (user-journey . ("той, хто збирає" "перед P1" "бачить пін снапшота, список експортованих і нерозвʼязаних символів, карту лінкування й розмір" "нерозвʼязані символи записані повністю, крок зупиняється; жодного тихого стаба"))
     (evidence-plan . "Pin the FPC 3.3.1 x86_64-embedded snapshot URL, SHA-256 and source commit; produce object dump, symbol export, undefined-symbol list, linker map and size; keep the FPC 3.2.2 -Tlinux experiment as a separate control.")
     (fail-safely . (("snapshot checksum or source commit differs from the pin" . "stop and re-pin") ("embedded target emits unresolved symbols" . "record every symbol and stop; never stub it silently") ("embedded compiler is unavailable" . "mark P0 incomplete; do not infer target unsupported")))
     (depends-on . ())
     (context . "2026-11-27 P0 bounded UNIT witness PASS: pinned archive SHA-256 a3e9e0a01c06b28acee6aca51c9d7a2980d965ac5180e8f53700fd2e000182a7, source commit 2e77266e1eafbc802fcb93f59eab356eb588263d, FPC 3.3.1-22061-g2e77266e1e. Unit compiles to ELF64, links with current ASM runtime and boots through OVMF/QEMU; serial transcript matches ASM baseline. MS_ABI_Default function pointer and Pascal callback execute in QEMU with register/shadow-space/alignment/callee-saved assertions. Minimal PROGRAM has five startup/init/finalize/threadvar hooks; exception+threadvar PROGRAM has 30 undefined dependencies. See docs/research/FPC-EMBEDDED-PROBE-2026-11-27.md and CI run 46071610953. No-op RTL stubs are not used. This closes toolchain feasibility for bounded kernel UNIT only; not full PROGRAM lifecycle or production migration.")
     (description . "ADR-006 P0: pin and test the upstream FPC x86_64-embedded compiler/RTL against our freestanding linker and target ABI. Prove object format, exported symbols, startup/runtime dependencies and undefined-symbol policy. Run FPC 3.2.2 -Tlinux only as a separate control; do not generalize Linux RTL failures to the embedded target. Evidence: checksum, object dump, undefined-symbol list, link map and QEMU witness when possible.")))

   ("WSM-OS-FPC-KERNEL-SKELETON" .
    ((priority . 9.9)
     (done . nil)
     (capabilities . (wsm-os pascal kernel boot uefi adr-006 qemu))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-FPC-TOOLCHAIN-PROBE))
     (level . pascal)
     (user-journey . ("розробник у QEMU" "після P0" "бачить на COM1 той самий рядок WSM-OS BOOT schema=1 arch=x86_64 status=ok" "відсутній handoff дає названу ABI-умову, а не тишу"))
     (evidence-plan . "After P0, compile with the pinned x86_64-embedded compiler; pass and validate the actual UEFI BootInfo/handoff in the Pascal entry; reject missing/malformed handoff with a named ABI condition; emit the unchanged BOOT line; require empty nm -u and compare the full normalized WSM-OS serial transcript against the ASM-owned artifacts/qemu-serial-transcript.txt. Require the Pascal mirror fixture to cmp identically to that baseline. The current -Tlinux prototype is partial evidence only.")
     (fail-safely . (("handoff record missing or unparsable" . "halt with a named ABI condition") ("COM1 never transmitter-ready" . "exit 39 path, no silent continue")))
     (description . "ADR-006 P1: a Pascal kernel stub receives the existing UEFI handoff and emits the unchanged WSM-OS BOOT schema=1 arch=x86_64 status=ok line on COM1. No Lisp evaluation yet. Fail closed on a missing or unparsable handoff record.")
     (context . "2026-11-27: a separate test-only FPC 3.3.1 -Tembedded UNIT now boots through the existing OVMF/QEMU image and matches the committed ASM serial transcript; it also executes the MS ABI function-pointer/callback fixture. This is stronger than the earlier FPC 3.2.2 -Tlinux prototype and uses no rtl_min.s no-op stubs. However the Pascal unit still ignores BootInfo: ASM _start parses it and passes RuntimeContext. P1 remains OPEN until Pascal receives/validates the actual BootInfo handoff and has missing/malformed/zero-offset negative witnesses. No production entry/runtime migration has occurred.")))

   ("WSM-OS-FPC-MECHANISM-MIGRATION" .
    ((priority . 9.5)
     (capabilities . (wsm-os pascal allocator gc roots migration adr-006 qemu))
     (origin . wsm-os-lisp)
     (level . pascal)
     (user-journey . ("розробник, що читає транскрипти" "після P2" "бачить ті самі транскрипти #71 і #64, згенеровані вже з Pascal-механізму" "будь-яка різниця в транскрипті відкочує міграцію, а не свідка"))
     (evidence-plan . "the #71 and #64 gates stay green with byte-identical transcripts after the move")
     (fail-safely . (("any witness transcript changes" . "revert the migration, not the witness") ("allocation OOM path differs" . "stop; behaviour parity is the acceptance")))
     (depends-on . (WSM-OS-FPC-PARITY-VERTICAL-W3))
     (description . "ADR-006 P3: move the allocators, arenas and GC root machinery into Pascal behind the same target ABI, keeping the #71 and #64 witnesses green with unchanged transcripts. Any behavioural difference is a defect in the migration, not a new design.")))

   ("WSM-OS-ASM-RETIREMENT" .
    ((priority . 8.5)
     (capabilities . (wsm-os assembly retirement adr-006 qemu))
     (origin . wsm-os-lisp)
     (level . asm)
     (user-journey . ("розробник механізму" "після P3" "бачить src/runtime.s, зведений до рівня-1 bootstrap, і зелені свідки на Pascal-боці" "червоний свідок лишає asm-шлях на місці; видалення чекає"))
     (evidence-plan . "every deleted mechanism has a green Pascal-side witness; check-runtime-symbols stays clean")
     (fail-safely . (("a witness is red on the Pascal side" . "keep the asm path; deletion waits")))
     (depends-on . (WSM-OS-FPC-MECHANISM-MIGRATION))
     (description . "ADR-006 P4: shrink src/runtime.s to the level-1 bootstrap minimum (context switch, interrupt entry, atomics) and delete the duplicated mechanism. Every deletion must be covered by a green witness on the Pascal side; nothing is removed on the strength of a plan.")))

   ("WSM-OS-FPC-C-FFI-BOUNDARY" .
    ((priority . 8.0)
     (capabilities . (wsm-os pascal c ffi abi ownership testing))
     (origin . wsm-os-lisp)
     (level . c)
     (github-issue . 116)
     (user-journey . ("розробник, який повторно використовує C-компонент" "до першого FFI-виклику" "бачить точний ABI, layout структур, правила ownership/lifetime та поведінку помилок" "невідповідність ABI або некоректний покажчик відхиляється до небезпечного доступу"))
     (evidence-plan . "Extend the isolated Pascal-to-C witness: scalar ABI, C-compatible struct layout, callbacks, borrowed/owned pointer rules, null/invalid argument negatives, and full edit-build-test timing against C-only implementation. Language choice is component-specific; no directory-based C allowlist.")
     (fail-safely . (("library ABI mismatch" . "fail closed before invoking the external function") ("borrowed pointer is null or invalid by contract" . "return a named error without dereference") ("ownership/lifetime is ambiguous" . "do not expose the binding until allocator/deallocator contract is explicit")))
     (depends-on . ())
     (context . "2026-11-27: hosted FPC 3.2.2↔GCC ABI probe passed in GitHub Actions run 46069934031: scalar cdecl, C record layout (size 16/value offset 8), C→Pascal callback with borrowed context, and null-argument negatives. This remains hosted Linux C ABI evidence, not kernel/freestanding/UEFI ABI.")
     (description . "Define a narrow, testable Pascal↔C ABI boundary for selected system libraries and components. Specify calling convention, integer widths, C record layout, callback rules, ownership/lifetime, error semantics and negative tests. Reuse existing C libraries where they are the technically sound choice; do not impose a blanket directory or language restriction.")))

   ("WSM-OS-FPC-HANDOFF-BOUNDARY" .
    ((priority . 9.7)
     (done . t)
     (capabilities . (wsm-os pascal boot uefi handoff fail-closed qemu adr-006))
     (origin . wsm-os-lisp)
     (level . pascal)
     (user-journey . ("kernel developer at boot: a missing or malformed bootloader record stops the target with a named ABI condition instead of booting into undefined behaviour, and the same bytes are read identically by Pascal and by assembly"))
     (evidence-plan . "four QEMU cells with pinned transcripts: valid, missing pointer, bad Optional tag, Some-with-zero; every cell also requires nm -u on the final kernel to be empty")
     (fail-safely . (("BootInfo pointer is null" . "ABI 0x48414E01, no allocation") ("Optional tag is neither 0 nor 1" . "ABI 0x48414E02 carrying the tag") ("tag says Some but the offset is zero" . "ABI 0x48414E03") ("Pascal and asm read different offsets" . "ABI 0x48414E04 carrying the Pascal value")))
     (depends-on . ())
     (description . "ADR-006 P1 remainder: Pascal reads the bootloader record itself instead of receiving a pre-parsed RuntimeContext*, validates it, and fails closed with a named condition on missing or malformed input. The record layout is the one documented in TARGET-BOOT-HANDOFF-ABI.md; a fourth check compares Pascal's reading with the assembly reading of the same bytes.")
     (context . "Completed 2026-11-27: both FPC 3.2.2 -Tlinux control and pinned FPC 3.3.1 x86_64-embedded UNIT gate pass. Embedded run 46072798082 = 4/4 OVMF/QEMU cells: valid -> canonical result; missing -> ABI source 1212239361; badtag -> source 1212239362 value 2; zerooffset -> source 1212239363. The Pascal unit reads BootInfo+0x58 Optional tag and +0x60 u64 byte-by-byte, then compares with Assembly wsm_target_phys_mem_offset; final kernel nm -u is empty and no rtl_min.s stubs are linked. Test-only --defsym mutations inject the three negatives. SCOPE: Assembly still discovers BootInfo and owns physical translation; Pascal reads the Assembly-owned saved_boot_info pointer. Four named cases are proven, not arbitrary malformed headers/versions. P2 parity remains open.")))

   ("WSM-OS-FPC-PARITY-VERTICAL-W3" .
    ((priority . 7.0)
     (done . nil)
     (capabilities . (research substrate parity measurement adr-006 qemu))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-FPC-KERNEL-SKELETON))
     (description . "ADR-006 measurement step W3: build equivalent minimal target witnesses twice - once through the current assembly mechanism and once through a Free Pascal object. Cover one successful wsm_cons allocation and one named OOM failure; compare scenario transcripts and measure the compile->image-build->QEMU-verify cycle. This prototype does not execute a Lisp reader/evaluator or prove the full REPL vertical. The result is evidence for or against ADR-006; it does not ratify it and does not change ADR-004.")
     (context . "PARTIAL 2026-11-27, docs/FPC-PARITY-P2.md. Historical Linux-target W3 remains 4/4 and its measured cycle is preserved as control (TCG QEMU, 3 repeats): COMPILE asm 102 ms vs Pascal 277 ms; image BUILD ~3.0 s and BOOT+verify ~12.4 s. P0/P1 embedded witnesses pass. Three-repeat embedded W3 run 46074055427 SUCCESS, artifact 15233758284: 12/12 ASM/Pascal value+named-OOM cells, canonical value pins byte-identical, all WSM-OS lines equal, final Pascal kernel nm -u empty. Medians on hosted AMD EPYC 9V74 (4 vCPU): compile asm 13 ms/Pascal 31 ms; image build 1173/1197 ms; QEMU+verify 1978/2018 ms. Host profile is preserved. The narrow embedded parity gate is green; P2 remains OPEN until physical i5-6400 cycle measurement, RAPL/human edit-time evidence and broader production/runtime parity. Hosted TCG timing is not physical performance or energy evidence.")))

   ("WSM-OS-GC-ROOT-MAP-WIRE" .
    ((priority . 9.62)
     (done . t)
     (capabilities . (wsm-os runtime memory garbage-collection roots cml qemu conformance))
     (origin . wsm-os-lisp)
     (github-issue . 64)
     (depends-on . (WSM-OS-GC-SAFEPOINT-CAPTURE))
     (description . "Consume a CML_GC_ROOT_MAP_V1 record at the real allocation boundary: a label-keyed wire plus a label -> final_pc binding table, resolved once at registration into the internal root map, with every malformed record rejected before any allocation can consult it. Distinguishes CERTIFIED, CERTIFIED-EMPTY, NOT-A-SAFEPOINT and INVALID. No collection.")
     (context . "Completed 2026-11-26. Wire header 32 bytes (magic GCRM, version 1, entry_count <= 256, stride 32, pc_base) and 32-byte entries (label_id, kind, register_mask, certified_empty, stack_root_count <= 2, frame_size, two stack offsets); binding rows 16 bytes (label_id, final_pc). wsm_gc_wire_register validates eagerly and fails closed with GC sources 0x47430003 duplicate label, 0x47430004 stack root, 0x47430005 unknown label, 0x47430006 wire invalid, 0x47430007 duplicate site. Gate scripts/check-gc-root-map-wire.sh = 5/5 PASS: certified (register roots plus one stack root whose computed address is asserted equal to caller_rsp_at_call + offset) and empty both allocate normally with value=(sym1 . sym2); unknown-label -> source=1195573253 value=9; bad-stack -> source=1195573252 value=0; dup-label -> source=1195573251 value=1. The #71 gate still passes against the widened 32-byte record with identical transcripts. SCOPE: wire records are hand-written fixtures; the runtime is proven able to consume such a record and reject malformed ones, producing it is CML's obligation; no mark, sweep, free list or stack scan.")))

   ("WSM-OS-CONSTITUTION-GC-OOM" .
    ((priority . 9.6)
     (capabilities . (wsm-os runtime memory garbage-collection oom qemu conformance))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-CONSTITUTION-FIRST-CLASS-CLOSURE-RUNTIME WSM-OS-GC-SAFEPOINT-CAPTURE WSM-OS-GC-ROOT-MAP-WIRE))
     (description . "Provide root enumeration and bounded collection for cons, closures and environments before widening heap value types. Exhaustion must yield a deterministic named target failure, not corruption or reset; prove live capture survival and deliberate OOM in hosted and QEMU.")))

   ("WSM-OS-BOXED-RATIONAL-RUNTIME-P0" .
    ((priority . 10.0)
     (level . asm)
     (component . boxed-runtime)
     (user-journey . ("CML-generated native code materializes a Rational through the neutral ABI and recovers the exact signed numerator and denominator." "Invalid inputs, forged handles, wrong kinds and exhaustion stop through named runtime conditions."))
     (fail-safely . ("zero denominator -> ABI violation; do not publish a handle" "non-Boxed or wrong-kind access -> Type" "zero, forged or unallocated handle and corrupt table metadata -> ABI violation" "full bounded arena -> OutOfMemory" "no reduction, float conversion, arithmetic or semantic coercion in runtime"))
     (evidence-plan . "Assemble and link the real pure-ASM runtime into a native x86-64 harness; prove exact i64 round-trip including signed limits, reserved PredicateBit handle isolation, wrong-kind/forged-handle rejection, zero-denominator rejection, OOM and corrupt-length rejection. Wire the gate into always-run CI and retain exact commit/CI evidence.")
     (origin . wsm-os-lisp)
     (github-issue . 45)
     (description . "Implement only the neutral ABI v11 Boxed Rational runtime mechanism. Preserve generic Tag::Boxed, RuntimeContext opacity and SENS/CML semantic ownership. This task does not implement Rational arithmetic or claim CML x86 code generation support.")))

   ("WSM-OS-CONSTITUTION-FULL-VALUES-ERRORS" .
    ((priority . 9.5)
     (capabilities . (wsm-os runtime strings bytes bignum rational errors qemu contract-3))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-CONSTITUTION-GC-OOM WSM-OS-CONSTITUTION-GLOBAL-ENV-DEFS))
     (description . "Implement immutable strings/bytes, bignums, normalized exact rationals and contract-3 named errors as distinct target representations. Preserve exactness and compare canonical values or exact error kinds against the oracle; no string-to-symbol or rational-to-float substitution.")))

   ("WSM-OS-CONSTITUTION-BATCH-QEMU-RUNNER" .
    ((priority . 9.8)
     (capabilities . (wsm-os cml qemu constitution conformance provenance testing))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-CONSTITUTION-FULL-VALUES-ERRORS WSM-OS-CONSTITUTION-GLOBAL-ENV-DEFS))
     (description . "Consume the CML constitutional manifest and run every stable fixture through hosted target and QEMU, emitting one machine-readable result per fixture with source, oracle, CML, ABI and image provenance. Unsupported or failed fixtures remain explicit; never count omission as coverage.")))

   ("WSM-OS-CONSTITUTION-READER-META-EVAL" .
    ((priority . 8.8)
     (capabilities . (wsm-os cml reader evaluator meta-eval qemu constitution))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-CONSTITUTION-BATCH-QEMU-RUNNER))
     (description . "After compiled constitutional fixtures pass, add the canonical bounded reader and run the existing WSM meta-evaluator on target so the unchanged Constitution can be loaded as data and evaluated. Keep parser/evaluator policy out of the kernel and capabilities separate.")))

   ("WSM-OS-RUNTIMECONTEXT-EXCLUSIVE-OWNERSHIP" .
    ((priority . 7.8)
     (capabilities . (rust memory-safety unsafe soundness runtime))
     (origin . wsm-os-lisp)
     (description . "crates/wsm-os-runtime's RuntimeContext::new / new_with_closures are unsafe fn whose entire safety contract -- 'the arena stays exclusively owned for the context's lifetime' -- is caller-enforced prose, not typestate. Nothing in the type system stops a second RuntimeContext being constructed over the same heap pointer/arena, which would violate every bounds-check invariant the rest of the crate (cell()/closure_descriptor()'s address-offset/alignment/len checks) relies on. Every other unsafe block in this crate carries a specific, locally-verifiable SAFETY comment tied to a check performed nearby; this constructor contract is the one place that pattern breaks down. In the current single-threaded bare-metal setting this is probably benign, but the gap between what ADR-003/DEFINITION-CAPSULE claim about bounded, capability-checked memory and what the type system actually proves here is real. Either encode exclusive ownership in the type (a marker/token that can't be duplicated, or making the constructor genuinely safe by construction) or add an explicit doc-comment + regression test demonstrating why a second RuntimeContext over the same arena cannot occur in this codebase's actual call graph today.")
     (done . (t . "wsl-nidana-1 2026-09-01: audited call graph (exactly 4 construction sites: 2 self-contained test helpers in wsm-os-runtime, plus wsm-os-kernel's single entry_point! kernel_main and wsm-os-hosted's main, each building one private arena once). Chose the checked-guard path over typestate to avoid touching #[repr(C)]'s FFI-facing layout: added a per-arena (not global) live-pointer registry (claim_arena/release_arena, AtomicUsize slots, no_std/no-alloc) that panics on a genuine same-pointer double-construction but doesn't false-positive on distinct concurrent arenas (parallel tests, future multi-context hosts); wired into new()/new_with_closures(), released via a new Drop impl. Regression tests added: constructing_a_second_context_over_the_same_arena_panics, dropping_a_context_releases_its_arena_for_reuse. Verified the guard is load-bearing, not decorative: temporarily disabled the two claim_arena call sites and confirmed the panic test then correctly fails (no panic fires); restored and re-confirmed 7/7 wsm-os-runtime tests pass. Also confirmed both real consumers still build clean: cargo build -p wsm-os-hosted and -p wsm-os-kernel --target x86_64-unknown-none --release, plus a hosted run still prints the unchanged (A . B) fixture result."))))

   ("WSM-OS-PCI-CAPABILITY-UNFORGEABILITY-HARDENING" .
    ((priority . 8.3)
     (capabilities . (wsm rust capability-model pci security))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-WSM-PCI-CONFIG-CAPABILITY-D1))
      (description . "wsm_pci_config_capability's current 'unforgeable' guarantee is thinner than ADR-003's prose implies: a capability is just a tagged Word, and validity today means 'decodes correctly AND equals the one constant this function hands out' -- which works only because exactly one capability ID exists. The moment a second capability class is admitted (MMIO, DMA, interrupts -- all named as expected primitive classes in ADR-003 section 2), equality-against-one-constant stops being a meaningful unforgeability check on its own; something has to actually distinguish which capability a Word represents and verify provenance, not just tag-shape. Design and prove a capability model that stays sound with more than one live capability ID before the next capability class (MMIO or DMA) is admitted -- do not add MMIO/DMA/virtqueue logic in this task, this is scoped to the capability-identity mechanism itself.")
      (done . (t . "Antigravity 2026-09-06: hardened capability model in crates/wsm-os-target/src/lib.rs with CapabilityKind (PciConfig, Mmio, Dma, Interrupt), 61-bit packed CapabilityDescriptor (45-bit nonce, 8-bit instance, 8-bit kind), and round-trip forgery tests. Updated substrate registry in wsm-os-kernel and reference verification in wsm-os-hosted. Reconciled bounds fixture transcript (value=12115145523094093838) and verified all QEMU UEFI tests (d1-pci-config-capability-fixture and d1-pci-config-bounds-fixture), clean runtime symbols (check-runtime-symbols.sh), definition capsule parity (check-definition-capsule.sh), and full workspace cargo test (44/44 pass)."))))

   ("WSM-OS-CAPABILITY-IDENTITY-CROSS-CLASS-ADVERSARIAL-WITNESS" .
    ((priority . 8.5)
     (capabilities . (wsm rust capability-model security qemu evidence))
     (origin . wsm-os-lisp)
     (depends-on . (WSM-OS-PCI-CAPABILITY-UNFORGEABILITY-HARDENING WSM-OS-VIRTIO-BLK-GUEST-DRIVER-Q6B))
     (context . "Done 2026-09-13. Hostile WSM fixture d3-mmio-identity-violation-adversarial-fixture: gains a genuine PCI-config capability from wsm_pci_config_capability, then attempts to reuse the same capability word as an MMIO capability on virtio-blk common-cfg STATUS (mmio-write32 pci 20 1). Class is part of capability identity: cross-class reuse is rejected before any volatile access. QEMU result: CONDITION kind=ABI source=1296649989 (0x4D494F05, MMIO wrong-capability-write), qemu exit 0x12 -> 37, no mmio-status volatile witness; value=12115145523094093838 identical to the d1-bounds PCI capability word. Deterministic: double --verify artifacts byte-identical. Evidence: docs/CAPABILITY-IDENTITY-ADVERSARIAL-EVIDENCE.md, artifacts/d3-...-qemu-serial-transcript.txt, script scripts/rebuild-and-run-capability-identity-adversarial-qemu.sh. No new mechanisms added (no DMA/interrupt/virtqueue logic).")
     (description . "Prove cross-class capability identity on the same QEMU substrate as the positive d1/d2 path: a well-formed capability of one class must be rejected as another class before any volatile access, beyond unit-level round-trip forgery tests. Scope is the capability-identity mechanism only; do not add MMIO/DMA/virtqueue logic in this task.")
     (done . t)))

   ("WSM-OS-TWO-WITNESSES-GRADUATION-CHECK" .
    ((priority . 6.5)
     (capabilities . (wsm-os documentation constitution evidence))
     (origin . ecosystem)
     (depends-on . (WSM-OS-CONSTITUTION-READER-META-EVAL WSM-OS-VIRTIO-BLK-GUEST-DRIVER-Q6B))
     (context . "From docs/WSM-TRAJECTORY-SYNTHESIS-2026-09-01.md (ecosystem, owner+session dialogue 2026-09-01): the two lines already converging are Line A / self-expression (reader -> evaluator -> meta-eval.wsm -> WSM evaluates WSM, i.e. WSM-OS-CONSTITUTION-READER-META-EVAL) and Line B / machine control (capability -> PCI -> virtio-blk -> WSM driver -> real device protocol, i.e. WSM-OS-VIRTIO-BLK-GUEST-DRIVER-Q6B). This is not a fifth direction and not new engineering -- it is the graduation check itself, gated on two witnesses existing at the same time, not on volume of code.")
     (description . "Once both dependencies have real QEMU evidence (a SELF-HOST WITNESS: meta-eval.wsm executes a nontrivial WSM program; and a MACHINE WITNESS: a WSM-authored driver.wsm controls a real/bounded device interface), confirm both hold simultaneously against the same pinned CML/target-contract revision, then update wsm-os/README.md's framing from 'research prototype' toward 'WSM is both its own semantic medium and a systems programming medium' -- only then, not before. Do not weaken either witness's own bar to make this land sooner; do not touch README before both are independently proven.")
     (done . ())))

  ("WSM-OS-BLOCK-OWNERSHIP-RESOLUTION" . (
    (priority . 5.5)
    (capabilities . (documentation ownership filesystem))
    (origin . ecosystem)
    (context . "Found 2026-09-04 during WSM-FS-CROSS-REPO-HARMONIZATION (ecosystem session): the block-mechanism owner named in the FS harmonization plan ('wsm-os-block', opaque bounded bytes, commit 3e0976a 'add bounded file-backed block mechanism') lives here in wsm-os-lisp (crates/wsm-os-block/, crates/wsm-os-fs-adapter/) -- NOT in the current wsm-os repository, which explicitly disclaims continuity with this lab ('це не продовження старої лабораторії wsm-os-lisp, нічого звідти не переноситься, окрім самої назви').")
    (description . "Resolve, don't assume: should wsm-os-block/wsm-os-fs-adapter migrate into wsm-os proper (breaking the stated non-continuation rule for this one crate), or does wsm-os-lisp stay the intended, still-live home for this specific piece of FS work despite the general disclaimer? Either answer is legitimate -- this task exists so the ambiguity is recorded and decided once, not silently assumed by whichever agent next touches FS harmonization.")
    (done . ())))

  ("WSM-OS-LISP-RAW-UEFI-HANDOFF-PROBE" . (
    (priority . 7.5)
    (capabilities . (x86_64 uefi bare-metal handoff exit-boot-services proof))
    (origin . wsm-os-lisp)
    (context . "Source inspiration: wsm-os/probe/exit-boundary-probe.c, which demonstrated verified ExitBootServices() crossing + raw 16550 UART logging on real GA-H170-Gaming 3 / i5-6400 hardware without UEFI services. In wsm-os-lisp, this is scoped strictly to proving the freestanding Lisp machine execution path can survive the raw boundary.")
    (done . (t . "Completed 2026-09-05. Proved architectural isolation: under bootloader_api 0.11.17, kernel_main executes strictly post-ExitBootServices with no firmware boot services available; serial I/O is 100% direct register port operations (inb/outb COM1 0x3F8); Lisp execution engine (wsm_entry, cons heap, closure arena, tail calls, VirtIO/PCI capability access) operates autonomously in freestanding x86_64 mode without importing non-Lisp wsm-os architecture. Documented in docs/RAW-UEFI-HANDOFF-EVIDENCE.md."))))

  ("WSM-OS-PURE-LISP-ASSEMBLY-M4" . (
    (priority . 10.0)
    (capabilities . (architecture x86_64 assembly uefi lisp zero-rust))
    (origin . wsm-os-lisp)
    (context . "2026-09-14: Owner directed architectural shift (ADR-004) to eliminate Rust from target runtime entirely (RUST = 0). C is eliminated as middleman; Lisp lowers directly to x86-64 assembly via CML. Pure assembly runtime (src/runtime.s) and UEFI entry (src/entry.s) replace all Rust crates.")
    (description . "Enforce ADR-004: zero Rust in production target runtime. Implement freestanding x86-64 assembly runtime and bootloader handoff, pure FAT12 UEFI disk builder, and verify full parity in QEMU.")
    (done . (t . "Completed 2026-09-14: Removed all Rust crates (9 crates, Cargo manifests, rust-toolchain). Implemented src/runtime.s, src/entry.s, src/drivers.s, scripts/build-uefi-image.sh, scripts/check-no-rust.sh. Verified QEMU boots purely assembled UEFI image with 100% parity value=(A . B) status=ok. All 8 verification checks pass."))))

  ("WSM-OS-LISP-MACHINE-PRIMITIVE-RDTSC" . (
    (priority . 10.0)
    (capabilities . (lisp cml machine-primitive rdtsc x86_64 uefi qemu proof))
    (origin . wsm-os-lisp)
    (depends-on . (WSM-OS-PURE-LISP-ASSEMBLY-M4))
    (context . "2026-09-14: Owner directive: Lisp is the sole source of behavior; assembly is physical machine mechanism only. No Rust->ASM or C->ASM translators. Established machine primitive architecture: Canon semantic registry ID 1153 (en: rdtsc, uk: такти-процесора) in my-lisp/lib/surface/semantic-registry.lisp, CML IR Ir::MachinePrim(MachineOp::Rdtsc), direct x86-64 lowering in CML emitting real `rdtsc` instruction, linked into pure freestanding UEFI image. Verified in QEMU: dynamic cycle count returned as canonical WSM fixnum.")
    (description . "Prove that Lisp can directly invoke a machine x86-64 primitive (rdtsc) without any Rust/C intermediate runtime. Verify end-to-end pipeline: .lisp -> CML -> generated .s (with rdtsc instruction) -> as -> pure freestanding builder -> QEMU -> real returned CPU ticks.")
    (done . (t . "Completed 2026-09-14: Implemented semantic ID 1153 in my-lisp, Ir::MachinePrim in CML, direct x86 lowering to `rdtsc` + fixnum tag. Built and executed artifacts/rdtsc-fixture.lisp through scripts/rebuild-and-run-rdtsc-qemu.sh. QEMU witness PASS: schema=1 value=27782023910 status=ok. Zero Rust or C runtime in production path."))))
  ("ARCHIVE-SCANNER-CLASSIFICATION-REGRESSION" . (
    (priority . 9.0)
    (done . t)
    (status . :superseded)
    (capabilities . (archive scanner documentation ci test-regression))
    (origin . wsm-os-lisp)
    (level . lisp)
    (user-journey . ("maintainer" "after the read-only Archive Scanner reports candidate debt" "receives findings that distinguish a real missing document/test gate from an already documented module or explicitly archived script" "false candidates are classified by tested evidence while genuine gaps remain visible"))
    (evidence-plan . "Add executable regression fixtures for dotted Pascal unit documentation references and scripts explicitly classified as historical in docs/LEGACY-PRE-ADR004-SCRIPTS.md. Wire the fixtures into archive-scanner.yml, run the fixtures and the scanner on the hosted runner, and retain the raw log, JSON report and SHA-256 artifact digest. Keep all unverified findings non-authoritative; only suppress a candidate when the exact documented reference or exact legacy inventory row proves the disposition.")
    (fail-safely . (("the docs do not contain the dotted module identifier" . "retain the documentation candidate as unverified") ("a script is not explicitly marked historical in the legacy inventory" . "retain its test-wiring candidate") ("the fixture suite fails" . "do not change scanner classifications; keep the raw failure") ("the scanner finds a gitlink integrity error" . "fail closed and preserve every mismatch")))
    (depends-on . ())
    (context . "Superseded by A8 implementation on main: scripts/scan-archive.py now matches full dotted Pascal unit identifiers with token boundaries and verifies legacy scripts only from an exact first-cell inventory row. tests/test_archive_classification.py covers positive and negative cases; A8 locally reports 8/8 classification assertions PASS. Hosted full-scan/report evidence remains assigned to A8 step 4 (run 48888277628), not this duplicate quest.")
    (runner-workplan . (:agent A8 :step 4 :workflow ".github/workflows/archive-scanner.yml" :script "scripts/scan-archive.py" :expected "PASS|FAIL" :artifact "evidence/archive-scan.digest" :run_id 48888277628 :run_url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48888277628" :head_sha "9aa1b2cb19850f40e022f523d7450b7181b61ba0" :local-classification-assertions "8/8 PASS" :sha256 nil :status :in-progress))

  ))

))
 (runner-workplan . (
   (:agent A1 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A1.digest" :run-id 48883393298 :job-id 150330599458 :digest "69ccb1b74c31c19c7eb16b525066036dc18ef47ab442926367a134af269d357b" :artifact-zip-sha256 "2fc77f7d5d91294886c27695f3a28441c569b274723e1109517d247b76535c0e" :gate "PASS" :result-line "RESULT: PASS" :scope "semantic-authority-check-only" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A2 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A2.digest" :run-id 48883393298 :job-id 150330600040 :digest "534aab00823c1238934d4f942ac2ef09d4599549dc37f9c90e46a0d876578247" :artifact-zip-sha256 "f697ec9a2dcaab4d6d76c95ef82652822b68e840dd2ea267182a6cdb2ca71680" :gate "FAIL" :result-line "RESULT: FAIL A2-CML-MIGRATION-FAIL: pre-Contract-12 SENS pin; no root AST/IR migration witness" :scope "upstream-cml-sens-pin-remains-pre-contract-12" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A3 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A3.digest" :run-id 48883393298 :job-id 150330600087 :digest "16a3a9acbee300410b225220b3b9e45133f56b648d262f6ce1c94df32e8b813e" :artifact-zip-sha256 "7b5959f5c9a9f8bb510f4e29ec55ee293251a8e4db0fa22e1077fa31a347aaeb" :gate "PASS" :result-line "RESULT: PASS" :scope "ABI-v11-contract12-target-authority-projection" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A4 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A4.digest" :run-id 48883393298 :job-id 150330599898 :digest "cd1f9d0f70ecba664f77b49b47469aff1779f83fb7dd7e82bb414dba09216c42" :artifact-zip-sha256 "eb1581b4d6d00246d3f152d58a4e34f725a526a86365fc6ba2d12cb2acbfe4c1" :gate "PASS" :result-line "RESULT: PASS" :scope "variance-pins-present-not-byte-identical-reproducibility" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A5 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A5.digest" :run-id 48883393298 :job-id 150330600234 :digest "25dc7506656a942fc54472fbe64518325c4cd37cbea80681c7bd31fac51a3caa" :artifact-zip-sha256 "a6fb393cc4aa049d634b4ecb1b38f563edddac101b2996c3c4be1016c56bc1c8" :gate "PASS" :result-line "RESULT: PASS" :scope "M0-M1-QEMU-mechanism-smoke-oracle-unbound" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A6 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A6.digest" :run-id 48883393298 :job-id 150330600189 :digest "312f5aef3db53afab19a173594fcec97c4271e8f63725b985c00b91406304be3" :artifact-zip-sha256 "adc874039b26accddc5d3304fda62e947db8350ef16481d1eab657fb46d32a3f" :gate "FAIL" :result-line "RESULT: FAIL PROBE_FATAL=archive_checksum_mismatch" :scope "FPC-embedded-toolchain-checksum-mismatch-before-compile" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A7 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A7.digest" :run-id 48883393298 :job-id 150330600053 :digest "41f210f0f98c3f5650b669641ba075af3002b811bc4208dc0cca0891e4541202" :artifact-zip-sha256 "ee4d7c2f9c9eb85371417ad28ecdd4f68b8a52d709445c97f084fabbf4d62c6c" :gate "PASS" :result-line "RESULT: PASS" :scope "Rust-WASI-lisp-machine-witness-24-records-plus-negative" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A8 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A8.digest" :run-id 48883393298 :job-id 150330600063 :digest "5f14138615568a63c739e90988829a196e878af421326ddd6aff3fda1b32904e" :artifact-zip-sha256 "ada5432ffc18a9f28ce038ce8310795f1f2f29287495a93430665c3d6e064290" :gate "FAIL" :result-line "RESULT: FAIL POLICY-ENFORCEMENT-FAIL: check-A*.sh not statically referenced/declaration absent" :scope "dynamic-matrix-script-discovery-mismatch" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A9 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A9.digest" :run-id 48883393298 :job-id 150330600206 :digest "5f14138615568a63c739e90988829a196e878af421326ddd6aff3fda1b32904e" :artifact-zip-sha256 "b06baf7486b2358db179adbc94071b5739fc885f620e7ff515c79946ace426c7" :gate "FAIL" :result-line "RESULT: FAIL POLICY-ENFORCEMENT-FAIL: static suite stopped before samples" :scope "measurement-not-produced-because-policy-gate-failed" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A10 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A10.digest" :run-id 48883393298 :job-id 150330600164 :digest "77a39dc3a79af3622916070bcbce958332872c7d234bb2fe155b5a448cd9d403" :artifact-zip-sha256 "5cdbbcf741bfe3d65199bafad46ed09a83e492ac959bd3da10f14ed1abd706cf" :gate "PASS" :result-line "RESULT: PASS" :scope "definition-capsule-v1-identity-and-byte-regeneration" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A11 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A11.digest" :run-id 48883393298 :job-id 150330600118 :digest "388a65c344e3d0c620922a6dab812ab6e7e5ed14d8167664982e2450acbc17d6" :artifact-zip-sha256 "219901a696b5dc9f2bc659c737d7969d46ec9be7b7f55e6071503dcaf85585c2" :gate "PASS" :result-line "RESULT: PASS" :scope "wasi-pin-map-verified-no-pin-movement" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A12 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A12.digest" :run-id 48883393298 :job-id 150330600230 :digest "13c149c8c7601cc86d24bf734159b09b91dab0b95693d779f8f8587323361c37" :artifact-zip-sha256 "c6ab5c5926acadde9fa303bef3c04ff42334aaedb0bd9ad5b7d0092442a30561" :gate "PASS" :result-line "RESULT: PASS" :scope "GC-root-map-wire-5-of-5-witnesses" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A13 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A13.digest" :run-id 48883393298 :job-id 150330599912 :digest "ee37c69283c94e78fe688371702c8c95584826d6983cfd87e3cc9551aa6f5786" :artifact-zip-sha256 "d1a4767b542437337257efa6b23b40d1a23b3487bdc47e323d203e4f2f408bed" :gate "PASS" :result-line "RESULT: PASS" :scope "hosted-GUI-and-ULisp-Pascal-reference-suites" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A14 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A14.digest" :run-id 48883393298 :job-id 150330600015 :digest "62c92b82d02031267a6589b9a6b38fe3a9907ec5d3a1bb2d0730fac347198b3d" :artifact-zip-sha256 "0da711e9144c807ec2ff9a253c40381d3f1435a9565091674d68a53bdaf4cbb5" :gate "FAIL" :result-line "RESULT: FAIL AssertionError: comparator refusal reason not recognized by test" :scope "negative-test-assertion-mismatch-not-identity-acceptance" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A14 :step 2 :workflow ".github/workflows/nvdriver-negative-tests.yml" :expected "PASS|FAIL" :artifact "evidence/A14-step2.digest" :run-id 48884524382 :job-id 150334654091 :digest "61a4a3ab3e3a41e5ce6ddfaa20011c883e17efb38ed2102d4bb71fefcfb6eb6a" :artifact-zip-sha256 "b25ed66d891af85acd0ddf1a92551200f3baf241e2082ad14b7fbf421b11c64f" :artifact-id 16572842624 :gate "FAIL" :result-line "RESULT: FAIL AssertionError: expected GP107 isolation or missing-identity reason; comparator returned explicit architectural isolation" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48884524382")
   (:agent A14 :step 3 :workflow ".github/workflows/nvdriver-negative-tests.yml" :expected "PASS|FAIL" :artifact "evidence/A14-step2.digest" :run-id 48884928999 :job-id 150336049147 :digest "96c681f7f0d0940799806d8dd6dd5b2d6d0524701b693028de4c837f8afb0f3b" :artifact-zip-sha256 "8553ebf9ec7e689b9808e68ac71c3a2ca437e0f03ed51df177a8fefd7a0438a0" :artifact-id 16574336017 :gate "FAIL" :result-line "RESULT: FAIL AssertionError: Expected MATCH for HARDENING, got N/A" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48884928999")
   (:agent A14 :step 4 :workflow ".github/workflows/nvdriver-negative-tests.yml" :expected "PASS|FAIL" :artifact "evidence/A14-step2.digest" :run-id 48885108937 :job-id 150336693123 :digest "3618d196ea246f0e17857aac2506703471103c817c01027211fa162644833530" :artifact-zip-sha256 "c75cbe47b4b5447ad7474ff642504ed1e2e606216f54517df945b0a3c3c8942b" :artifact-id 16574856830 :gate "FAIL" :result-line "RESULT: FAIL AssertionError: Expected PARTIAL_MATCH for UVM_CRC differing tables, got N/A" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48885108937")
   (:agent A14 :step 5 :workflow ".github/workflows/nvdriver-negative-tests.yml" :expected "PASS|FAIL" :artifact "evidence/A14-step2.digest" :run-id 48885254564 :job-id 150337216718 :digest "1cf07972831d70727498047247712b2bfc5a0d3eb45e9d6bc7ca5e5eac19e00a" :artifact-zip-sha256 "cc76bdc76baeb687fc25bf4e3f57e69a28ac0d752cde9c58120293bd5d5deaae" :artifact-id 16573527308 :gate "PASS" :result-line "RESULT: PASS" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48885254564")
   (:agent A15 :step 1 :workflow ".github/workflows/agent-swarm.yml" :expected "PASS|FAIL" :artifact "evidence/A15.digest" :run-id 48883393298 :job-id 150330600001 :digest "3cd5555a207659f7862593173543fd4bdeab66955c7a0637d1b2f56b526ce9b0" :artifact-zip-sha256 "b0e7289d5789e961048442000035693c392c3c1d486a0615eb96415bcf45afcc" :gate "PASS" :result-line "RESULT: PASS" :scope "task-dag-only-not-graduation" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883393298")
   (:agent A8 :quest "Політика без зубів" :run "48884118129" :digest "af8bdf25373458eb9f809ccaea50ba34244c10f4f453e6d6cbb3e6f19116f8e7" :gate PASS :xp 1)

   (:heartbeat :agent A8 :turn 3 :state RECORD :last-run "48886431497")
   (:agent A8 :step 2 :workflow ".github/workflows/archive-scanner.yml" :run-id 48886431497 :job-id 150341351596 :artifact-id 16573218957 :digest "f2850a62d864a6cc6febedfaa820f5d65dfdaa4f7ecccb1371804b37017b5257" :artifact-zip-sha256 "b029a4cee8735e1bdfa8af2e1824e830d21fe185d7802e40ed70ba9c15fbbcaf" :gate "PASS" :result-line "RESULT: PASS" :scope "354 tracked paths; 4 TODO hits (3 self/metadata noise), 1 unverified docs candidate, 0 pin errors, 1 unverified test wiring candidate" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48886431497")
   (:heartbeat :agent A8 :turn 15 :state RECORD :last-run "48887824938")
   (:heartbeat :agent A8 :turn 21 :state RECORD :last-run "48888277628")
   (:handoff :to A15 :run "48888081430" :ask "Can the hosted Actions runner backlog be cleared or a runner slot made available for queued Archive Scanner jobs?")
   (:agent A8 :quest "A8-ARCHIVE-SCANNER-LEGACY-TEST-DISPOSITION" :run "48888277628" :status :in-progress :local-classification-assertions "8/8 PASS" :xp 0)
   (:heartbeat :agent A8 :turn 21 :state PULL :last-run "48888426416")
   (:heartbeat :agent A8 :turn 24 :state RECORD :last-run "48888822413")
   (:agent A8 :quest "Політика без зубів" :run "48885314531" :digest "a4f79f0c5b950a9bf078fd77372794967134879f5b2dfb5f21621dfd3f86368c" :gate PASS :xp 1 :workflow ".github/workflows/a8-policy-enforcement.yml" :log-sha256 "1f34f0c7af278bf01a79036e849b9ae9b5983159b11ce114bf2dd7af681c40bc" :artifact-id 16572987831 :result "RESULT: PASS" :run-url "https://github.com/juv4uk/wsm-os-lisp/actions/runs/48885314531")
 ))
)
