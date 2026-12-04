# shellcheck shell=bash
# activate.sh - add N'Ko to a user's GNOME input sources. Sourced by install-nko.sh.

KEYBOARD_DEFAULTS="${KEYBOARD_DEFAULTS:-/etc/default/keyboard}"

# Run gsettings inside the target user's session. $1 = user, rest = arguments.
user_gsettings() {
    local user="$1" uid
    shift
    uid="$(id -u "${user}")" || return 1
    sudo -u "${user}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" gsettings "$@"
}

# Print the new input-sources value: $1 (current value) with N'Ko appended.
# An empty list means GNOME is using the system layout, so that layout is
# written out first; otherwise the user would be left with N'Ko only.
nko_new_sources() {
    python3 -I - "$1" "${KEYBOARD_DEFAULTS}" << 'PY'
import ast, shlex, sys

current, defaults = sys.argv[1].strip(), sys.argv[2]
if current.startswith("@a(ss)"):
    current = current[len("@a(ss)"):].strip()
sources = ast.literal_eval(current)

if not sources:
    conf = {}
    try:
        with open(defaults, encoding="utf-8") as f:
            for line in f:
                key, sep, value = line.strip().partition("=")
                if sep and not key.startswith("#"):
                    conf[key] = "".join(shlex.split(value))
    except FileNotFoundError:
        pass
    layouts = conf.get("XKBLAYOUT", "").split(",")
    variants = conf.get("XKBVARIANT", "").split(",")
    for i, layout in enumerate(layouts):
        if layout:
            variant = variants[i] if i < len(variants) else ""
            sources.append(("xkb", f"{layout}+{variant}" if variant else layout))
    if not sources:
        sources = [("xkb", "us")]

if ("xkb", "nqo") not in sources:
    sources.append(("xkb", "nqo"))
print(repr(sources))
PY
}

# Add N'Ko for user $1. Returns non-zero, changing nothing, if the current
# sources cannot be read; also non-zero if the change did not take effect.
activate_nko() {
    local user="$1" schema="org.gnome.desktop.input-sources" current new
    if ! current="$(user_gsettings "${user}" get "${schema}" sources)"; then
        echo "Could not read input sources for ${user}; nothing changed." >&2
        return 1
    fi
    if [[ "${current}" == *"('xkb', 'nqo')"* ]]; then
        echo "N'Ko layout is already present in GNOME input sources for ${user}."
        return 0
    fi
    if ! new="$(nko_new_sources "${current}")"; then
        echo "Unexpected input sources value '${current}'; nothing changed." >&2
        return 1
    fi
    # Read the value back: without a session bus, 'set' can exit 0 and save nothing.
    if ! user_gsettings "${user}" set "${schema}" sources "${new}" ||
        [[ "$(user_gsettings "${user}" get "${schema}" sources)" != *"('xkb', 'nqo')"* ]]; then
        echo "Could not save input sources for ${user}." >&2
        return 1
    fi
    echo "Input sources for ${user} are now: ${new}"
}
