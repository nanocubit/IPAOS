import subprocess, sys, pathlib

SRC = pathlib.Path("Sources/IPAOSBrowserEngine/BrowserReferenceValidator.swift")
MUTANTS = [
    ("tab: reference check removed", "reference.tabID == context.tabID, ", ""),
    ("tab: snapshot check removed", ", snapshot.tabID == context.tabID", ""),
    ("epoch: reference check removed", "guard reference.documentEpoch == context.documentEpoch,", "guard true,"),
    ("epoch: snapshot check removed", "snapshot.documentEpoch == context.documentEpoch else", "true else"),
    ("nonce: reference check removed", "guard reference.documentNonce == context.documentNonce,", "guard true,"),
    ("nonce: snapshot check removed", "snapshot.documentNonce == context.documentNonce else", "true else"),
    ("snapshot id check removed", "guard reference.snapshotID == snapshot.id else", "guard true else"),
    ("future timestamp check removed", "guard age >= 0 else", "guard true else"),
    ("expiry check removed", "guard age <= maxSnapshotAge else", "guard true else"),
    ("age limit check removed", "guard maxSnapshotAge.isFinite, maxSnapshotAge >= 0 else", "guard true else"),
    ("duplicate check removed", "guard matches.count == 1 else", "guard true else"),
    ("visibility check removed", "if action.requiresVisible && !element.isVisibleByStyle", "if false && !element.isVisibleByStyle"),
    ("enabled check removed", "if action.requiresEnabled && !element.isEnabled", "if false && !element.isEnabled"),
    ("editable check removed", "if action.requiresEditable && !element.isEditable", "if false && !element.isEditable"),
    ("sensitive check removed", "if action == .type && element.isSensitive", "if false && element.isSensitive"),
]
# duplicateElementID недостижим через публичный API: BrowserSnapshot запрещает дубликаты.
# Эквивалентный мутант, выживание ожидаемо.
EXPECTED_SURVIVORS = {"duplicate check removed"}

original = SRC.read_text()
survived, invalid = [], []
try:
    for name, old, new in MUTANTS:
        assert old in original, f"строка мутанта не найдена в исходнике: {name}"
        SRC.write_text(original.replace(old, new, 1))
        r = subprocess.run(["swift", "test", "--filter", "ValidatorTests"], capture_output=True, text=True)
        out = r.stdout + r.stderr
        if r.returncode == 0:
            survived.append(name); print("SURVIVED", name)
        elif "Executed" not in out:
            invalid.append(name); print("BUILD ERROR (мутант недействителен)", name)
        else:
            print("killed  ", name)
finally:
    SRC.write_text(original)

unexpected = [n for n in survived if n not in EXPECTED_SURVIVORS]
print(f"\nвыжили неожиданно: {unexpected}\nнедействительные: {invalid}")
sys.exit(1 if unexpected or invalid else 0)
