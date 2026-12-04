import re
import shlex
import subprocess
import sys
from pathlib import Path

directory, backup = map(Path, sys.argv[1:3])
action, value = sys.argv[3:]
main = directory / "sshd_config"
allowed_includes = {"sshd_config.d/*.conf", str(directory / "sshd_config.d/*.conf")}
password_options = {"passwordauthentication", "kbdinteractiveauthentication",
                    "challengeresponseauthentication"}

def read_config(path, allow_include):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"{path}: ожидается обычный файл")
    original = path.read_bytes().decode("utf-8", errors="surrogateescape")
    lines = []
    includes = False
    in_match = False
    for line in original.splitlines(keepends=True):
        match = re.match(r"^[ \t]*([a-zA-Z]+)(?=[\s=]|$)", line)
        directive = match.group(1).lower() if match else ""
        if directive == "match":
            in_match = True
        if directive == "include":
            arguments = shlex.split(line[match.end():].lstrip(" \t="), comments=True)
            if not allow_include or in_match or not arguments or set(arguments) - allowed_includes:
                raise ValueError(f"{path}: нестандартный Include")
            includes = True
        if action == "password" and in_match and directive in password_options:
            raise ValueError(f"{path}: параметры паролей внутри Match требуют ручной настройки")
        if action == "root-login" and in_match and directive == "permitrootlogin":
            raise ValueError(f"{path}: PermitRootLogin внутри Match требует ручной настройки")
        if action == "port" and directive == "port":
            line = "# server-admin: прежняя настройка " + line.lstrip()
        lines.append(line)
    return original, "".join(lines), includes

try:
    original, content, includes = read_config(main, True)
    if action == "port":
        # Удаляем предыдущую строку скрипта, чтобы повторные смены порта не копили строки.
        content = re.sub(r"^# server-admin: прежняя настройка Port [0-9]+ # server-admin\r?\n",
                         "", content, flags=re.MULTILINE)
        content = f"Port {value} # server-admin\n" + content
    else:
        if action == "password" and value in {"yes", "no"}:
            settings = {"PasswordAuthentication": value}
            if value == "no":
                settings["KbdInteractiveAuthentication"] = "no"
        elif action == "root-login" and value in {"yes", "no", "prohibit-password", "forced-commands-only"}:
            settings = {"PermitRootLogin": value}
        else:
            raise ValueError("Недопустимый режим SSH")
        for option, state in settings.items():
            managed = rf"^{option} [a-z-]+ # server-admin\r?\n"
            content = f"{option} {state} # server-admin\n" + re.sub(
                managed, "", content, flags=re.MULTILINE
            )

    files = [(main, original, content)]
    if includes:
        for path in sorted((directory / "sshd_config.d").glob("*.conf")):
            if not path.name.startswith("."):
                original, content, _ = read_config(path, False)
                files.append((path, original, content))

    for path, original, content in files:
        if original != content:
            relative = path.relative_to(directory)
            saved = backup / "original" / relative
            candidate = backup / "candidate" / relative
            saved.parent.mkdir(parents=True, exist_ok=True)
            candidate.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(["cp", "-a", "--", path, saved], check=True)
            candidate.write_bytes(content.encode("utf-8", errors="surrogateescape"))
except (OSError, ValueError, subprocess.CalledProcessError) as exc:
    sys.exit(str(exc))
