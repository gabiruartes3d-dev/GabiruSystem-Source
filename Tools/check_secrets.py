from __future__ import annotations

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
IGNORED_PARTS = {
    ".git",
    ".dart_tool",
    ".gradle",
    ".idea",
    ".kotlin",
    ".vscode",
    "Artifacts",
    "Deploy",
    "Output",
    "App_Data",
    "bin",
    "build",
    "obj",
    "signing",
}
BLOCKED_SUFFIXES = {
    ".jks",
    ".key",
    ".keystore",
    ".p12",
    ".pem",
    ".pfx",
    ".publishsettings",
}
PATTERNS = {
    "GitHub token": re.compile(rb"(?:ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})"),
    "Google API key": re.compile(rb"AIza[0-9A-Za-z_-]{30,}"),
    "OpenAI key": re.compile(rb"sk-[A-Za-z0-9_-]{20,}"),
    "AWS access key": re.compile(rb"AKIA[0-9A-Z]{16}"),
    "MongoDB credentials": re.compile(rb"mongodb\+srv://(?!USUARIO:SENHA)[^\s\"']+"),
}


def should_scan(path: Path) -> bool:
    relative = path.relative_to(ROOT)
    return not any(part in IGNORED_PARTS for part in relative.parts)


def main() -> int:
    failures: list[str] = []
    private_key_marker = b"-----BEGIN " + b"PRIVATE KEY-----"
    for path in ROOT.rglob("*"):
        if not path.is_file() or not should_scan(path):
            continue
        relative = path.relative_to(ROOT).as_posix()
        if path.suffix.lower() in BLOCKED_SUFFIXES:
            failures.append(f"Arquivo sensível bloqueado: {relative}")
            continue
        try:
            content = path.read_bytes()
        except OSError:
            continue
        if private_key_marker in content:
            failures.append(f"Chave privada encontrada: {relative}")
        for label, pattern in PATTERNS.items():
            if pattern.search(content):
                failures.append(f"{label} encontrado em: {relative}")

    if failures:
        print("Falha na verificação de segredos:")
        for failure in failures:
            print(f"- {failure}")
        return 1
    print("Verificação de segredos concluída sem ocorrências.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
