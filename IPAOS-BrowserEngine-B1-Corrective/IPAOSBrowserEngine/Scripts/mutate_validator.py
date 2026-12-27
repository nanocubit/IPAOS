"""Проверка мутациями для BrowserReferenceValidator.

Гарантии скрипта:
  1. baseline: без мутаций целевой набор зелёный, и выполнено ровно столько тестов, сколько объявлено в ValidatorTests.swift;
  2. каждый мутант должен быть убит ожидаемым тестом (а не любым падением);
  3. сборочная ошибка не считается «убитым» мутантом;
  4. SHA-256 исходника до и после мутаций совпадает.
Запускать из корня пакета: python3 Scripts/mutate_validator.py
"""
import hashlib, pathlib, re, subprocess, sys

SRC = pathlib.Path("Sources/IPAOSBrowserEngine/BrowserReferenceValidator.swift")
TESTS = pathlib.Path("Tests/IPAOSBrowserEngineTests/ValidatorTests.swift")
SUITE = "ValidatorTests"

# (название, исходная строка, замена, тесты, из которых хотя бы один обязан упасть)
MUTANTS = [
    ("tab: reference check removed", "reference.tabID == context.tabID, ", "", {"testWrongTabInReference"}),
    ("tab: snapshot check removed", ", snapshot.tabID == context.tabID", "", {"testWrongTabInSnapshot"}),
    ("epoch: reference check removed", "guard reference.documentEpoch == context.documentEpoch,", "guard true,", {"testEpochInReference"}),
    ("epoch: snapshot check removed", "snapshot.documentEpoch == context.documentEpoch else", "true else", {"testEpochInSnapshot"}),
    ("nonce: reference check removed", "guard reference.documentNonce == context.documentNonce,", "guard true,", {"testNonceInReference"}),
    ("nonce: snapshot check removed", "snapshot.documentNonce == context.documentNonce else", "true else", {"testNonceInSnapshot"}),
    ("snapshot id check removed", "guard reference.snapshotID == snapshot.id else", "guard true else", {"testDifferentSnapshotID"}),
    ("future timestamp check removed", "guard age >= 0 else", "guard true else", {"testFutureSnapshotRejected"}),
    ("expiry check removed", "guard age <= maxSnapshotAge else", "guard true else", {"testSnapshotAgeBoundary"}),
    ("age limit check removed", "guard maxSnapshotAge.isFinite, maxSnapshotAge >= 0 else", "guard true else", {"testInvalidAgeLimitRejected"}),
    ("duplicate check removed", "guard matches.count == 1 else", "guard true else", None),   # эквивалентный мутант
    ("visibility check removed", "if action.requiresVisible && !element.isVisibleByStyle", "if false && !element.isVisibleByStyle", {"testInvisible"}),
    ("enabled check removed", "if action.requiresEnabled && !element.isEnabled", "if false && !element.isEnabled", {"testEachAvailabilityFlagDisables"}),
    ("editable check removed", "if action.requiresEditable && !element.isEditable", "if false && !element.isEditable", {"testNotEditableAndRegionIsNotATarget"}),
    ("sensitive check removed", "if action == .type && element.isSensitive", "if false && element.isSensitive", {"testSensitiveBlockedForTypeOnly"}),
]
# duplicateElementID недостижим через публичный API (BrowserSnapshot запрещает дубликаты): выживание ожидаемо.
EXPECTED_SURVIVORS = {"duplicate check removed"}


def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()

def run_suite():
    r = subprocess.run(["swift", "test", "--filter", SUITE], capture_output=True, text=True)
    out = r.stdout + r.stderr
    totals = re.findall(r"Executed (\d+) tests?, with (\d+) failures?", out)
    executed, failures = (int(totals[-1][0]), int(totals[-1][1])) if totals else (0, 0)
    failed = {m.group(1) for line in out.splitlines()
              if "Test Case" in line and "failed" in line and (m := re.search(r"(test\w+)", line))}
    return r.returncode, out, executed, failures, failed

declared = len(re.findall(r"func (test\w+)\(", TESTS.read_text()))
original_hash = sha(SRC)
original = SRC.read_text()
problems = []

rc, out, executed, failures, failed = run_suite()
if rc != 0 or failures != 0 or executed != declared or SUITE not in out:
    print(f"BASELINE НЕ ЗЕЛЁНЫЙ: rc={rc}, выполнено={executed}, объявлено={declared}, падений={failures}")
    sys.exit(2)
print(f"baseline: {executed}/{declared} тестов зелёные")

survived, invalid, wrong_killer = [], [], []
try:
    for name, old, new, expected in MUTANTS:
        assert original.count(old) == 1, f"строка мутанта должна встречаться ровно один раз: {name}"
        SRC.write_text(original.replace(old, new, 1))
        rc, out, executed, failures, failed = run_suite()
        if rc == 0:
            survived.append(name); print("SURVIVED ", name)
        elif executed == 0:
            invalid.append(name); print("BUILD ERROR (мутант недействителен)", name)
        elif expected is not None and not (failed & expected):
            wrong_killer.append((name, sorted(failed))); print("KILLED BY WRONG TEST", name, sorted(failed))
        else:
            print("killed   ", name, sorted(failed))
finally:
    SRC.write_text(original)

if sha(SRC) != original_hash:
    print("ИСХОДНИК НЕ ВОССТАНОВЛЕН: хэш изменился"); sys.exit(3)

unexpected = [n for n in survived if n not in EXPECTED_SURVIVORS]
print(f"\nвыжили неожиданно: {unexpected}\nнедействительные: {invalid}\nубиты не тем тестом: {wrong_killer}")
sys.exit(1 if unexpected or invalid or wrong_killer else 0)
