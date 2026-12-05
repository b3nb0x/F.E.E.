#!/bin/sh
# F.E.E. – Fully Examine Everything | Installer
# Läuft mit sh und bash auf allen gängigen Distributionen (Ubuntu, Mint, Debian,
# Fedora, RHEL, Arch, Manjaro, openSUSE, Nobara ...).
#
# Installation:  curl -fsSL https://raw.githubusercontent.com/b3nb0x/F.E.E./main/install.sh | sh
# Alternativ:    sh install.sh [--optionen]
#
# Optionen:
#   --agent <hermes|claude|vibe|codex|cursor|all>   Ziel-Agent (Standard: alle erkannten)
#   --deps          OCR-/Dokumenten-Werkzeuge installieren (tesseract, poppler, libreoffice)
#   --mandate-dir <pfad>   Basisordner für Mandate (Standard: ~/FEE-Mandate)
#   --update        Bestehende Installation aktualisieren
#   --uninstall     F.E.E. entfernen
#   --list-agents   Nur erkannte Agenten anzeigen
#   --install-agent <name>  Agent installieren, wenn keiner gefunden wurde (Menue)
#   -h | --help     Diese Hilfe

set -eu

REPO_URL="https://github.com/b3nb0x/F.E.E."
BRANCH="${FEE_BRANCH:-main}"
TMPDIR_FEE="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_FEE"' EXIT
MANDATE_DIR="${FEE_MANDATE_DIR:-$HOME/FEE-Mandate}"
ACTION="install"
WANT_AGENT=""
INSTALL_DEPS=0
MANDATE_DIR_SET=0

# ---------------------------------------------------------------- Erkennung

detect_distro() {
    # /etc/os-release ist der Standard auf allen modernen Distributionen
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO_ID="${ID:-unknown}"
        DISTRO_LIKE="${ID_LIKE:-}"
        DISTRO_PRETTY="${PRETTY_NAME:-unbekannt}"
    else
        DISTRO_ID="unknown"; DISTRO_LIKE=""; DISTRO_PRETTY="unbekannt"
    fi
}

pkg_manager() {
    case "$DISTRO_ID $DISTRO_LIKE" in
        *debian*|*ubuntu*|*mint*|*pop*|*nobara*) echo "apt" ;;
        *fedora*|*rhel*|*centos*)                echo "dnf" ;;
        *suse*)                                  echo "zypper" ;;
        *arch*|*manjaro*)                        echo "pacman" ;;
        *)                                       echo "" ;;
    esac
}

install_deps() {
    PM="$(pkg_manager)"
    echo ">> OCR-/Dokumenten-Werkzeuge installieren (Distro: $DISTRO_PRETTY)"
    case "$PM" in
        apt)
            sudo apt-get update &&
            sudo apt-get install -y git tesseract-ocr tesseract-ocr-deu poppler-utils libreoffice catdoc ;;
        dnf)
            sudo dnf install -y git tesseract tesseract-langpack-deu poppler-utils libreoffice-office catdoc ;;
        zypper)
            sudo zypper install -y git tesseract tesseract-ocr-langpack-deu poppler-tools libreoffice catdoc ;;
        pacman)
            sudo pacman -S --needed --noconfirm git tesseract tesseract-data-deu poppler libreoffice-fresh catdoc ;;
        "")
            echo "!! Paketmanager nicht erkannt. Bitte manuell installieren:"
            echo "   git, tesseract (+ deutsche Sprache), poppler-utils/pdftotext, libreoffice" ;;
    esac
}

detect_agents() {
    FOUND=""
    command -v hermes >/dev/null 2>&1 || [ -d "$HOME/.hermes" ] && FOUND="$FOUND hermes"
    [ -d "$HOME/.claude" ] && FOUND="$FOUND claude"
    [ -d "$HOME/.vibe" ]   && FOUND="$FOUND vibe"
    [ -d "$HOME/.codex" ]  && FOUND="$FOUND codex"
    [ -d "$HOME/.cursor" ] && FOUND="$FOUND cursor"
    # sh-sicher: found-liste normalisieren
    FOUND="$(echo "$FOUND" | tr -s ' ')"
}

agent_dest() {
    case "$1" in
        hermes) echo "$HOME/.hermes/skills/fee" ;;
        claude) echo "$HOME/.claude/plugins/fee" ;;
        vibe)   echo "$HOME/.vibe/skills/fee" ;;
        codex)  echo "$HOME/.codex/skills/fee" ;;
        cursor) echo "$HOME/.cursor/skills/fee" ;;
    esac
}

# ---------------------------------------------------------------- Download

fetch_repo() {
    if [ -n "${FEE_SOURCE_DIR:-}" ]; then
        # lokaler Checkout statt Download (Entwicklung, Tests, Offline-Installation)
        echo ">> Verwende lokale Quelle: $FEE_SOURCE_DIR"
        cp -R "$FEE_SOURCE_DIR" "$TMPDIR_FEE/repo"
        return 0
    fi
    echo ">> Lade F.E.E. herunter ($BRANCH) ..."
    if command -v git >/dev/null 2>&1; then
        git clone --depth 1 -b "$BRANCH" "$REPO_URL" "$TMPDIR_FEE/repo"
    elif command -v curl >/dev/null 2>&1; then
        mkdir -p "$TMPDIR_FEE/repo"
        curl -fsSL "https://github.com/b3nb0x/F.E.E./archive/$BRANCH.tar.gz" \
            | tar -xz --strip-components=1 -C "$TMPDIR_FEE/repo"
    else
        echo "!! Weder git noch curl gefunden. Bitte installieren (git oder curl)." >&2
        exit 1
    fi
}


install_agent() {
    # Installiert einen Agenten, falls keiner gefunden wurde (Nutzer-Auswahl).
    AGENT="$1"
    echo ">> Installiere Agent: $AGENT"
    case "$AGENT" in
        hermes)
            echo "   Offizieller Hermes-Installer (Nous Research):"
            if command -v curl >/dev/null 2>&1; then
                sh -c 'curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash' || \
                    echo "!! Installation fehlgeschlagen – bitte manuell: https://github.com/NousResearch/hermes-agent"
            else
                echo "!! curl nicht gefunden – bitte manuell installieren."
            fi
            ;;
        claude)
            if command -v npm >/dev/null 2>&1; then
                npm install -g @anthropic-ai/claude-code || \
                    echo "!! Installation fehlgeschlagen – bitte manuell: https://claude.com/claude-code"
            else
                echo "!! npm nicht gefunden (Node.js noetig) – bitte manuell: https://claude.com/claude-code"
            fi
            ;;
        codex)
            if command -v npm >/dev/null 2>&1; then
                npm install -g @openai/codex || \
                    echo "!! Installation fehlgeschlagen – bitte manuell: https://developers.openai.com/codex/cli"
            else
                echo "!! npm nicht gefunden – bitte manuell installieren."
            fi
            ;;
        vibe)
            echo "   Mistral Vibe Code: siehe https://docs.mistral.ai/vibe/code"
            echo "   (Installation gemaess aktueller Mistral-Dokumentation; danach F.E.E.-Installer erneut ausfuehren)"
            ;;
        cursor)
            echo "   Cursor ist eine Desktop-App: https://cursor.com/download"
            echo "   Nach der Installation F.E.E.-Installer erneut ausfuehren."
            ;;
    esac
}

choose_agent() {
    # Interaktive Auswahl, wenn kein Agent erkannt wurde.
    echo ">> Kein Agent gefunden. Welchen moechtest du installieren?"
    echo "   1) Hermes Agent (Nous Research)"
    echo "   2) Claude Code (Anthropic)"
    echo "   3) Codex CLI (OpenAI)"
    echo "   4) Mistral Vibe Code"
    echo "   5) Cursor (Desktop-App)"
    printf " Auswahl [1-5]: "
    if [ -r /dev/tty ]; then
        read CHOICE < /dev/tty
    else
        read CHOICE
    fi
    case "$CHOICE" in
        1) echo "hermes" ;;
        2) echo "claude" ;;
        3) echo "codex" ;;
        4) echo "vibe" ;;
        5) echo "cursor" ;;
        *) echo "" ;;
    esac
}

# ---------------------------------------------------------------- Installation

copy_plugin() {
    # Plugin-Code erneuern, Nutzerdaten in memory/ (Mandate, Registry, Notizen,
    # Bibliotheks-Index) aber behalten. Erst neben dem Ziel aufbauen und dann
    # tauschen: bricht ein Schritt ab (set -e), bleibt die alte Installation heil.
    DEST="$1"
    NEW="$DEST.neu.$$"
    rm -rf "$NEW"
    cp -R "$TMPDIR_FEE/repo" "$NEW"
    rm -rf "$NEW/.git"
    if [ -d "$DEST/memory" ]; then
        mv "$NEW/memory" "$NEW/memory.vorlagen"
        cp -Rp "$DEST/memory" "$NEW/memory"
        # neue Vorlagen ergänzen, vorhandene Dateien nie überschreiben
        (cd "$NEW/memory.vorlagen" && find . -type f) | while IFS= read -r f; do
            if [ ! -e "$NEW/memory/$f" ]; then
                mkdir -p "$(dirname "$NEW/memory/$f")"
                cp -p "$NEW/memory.vorlagen/$f" "$NEW/memory/$f"
            fi
        done
        rm -rf "$NEW/memory.vorlagen"
    fi
    if [ -e "$DEST" ]; then
        mv "$DEST" "$DEST.alt.$$"
        mv "$NEW" "$DEST"
        rm -rf "$DEST.alt.$$"
    else
        mv "$NEW" "$DEST"
    fi
}

install_to_agent() {
    AGENT="$1"
    DEST="$(agent_dest "$AGENT")"
    echo ">> Installiere für Agent: $AGENT -> $DEST"
    mkdir -p "$(dirname "$DEST")"
    copy_plugin "$DEST"
    # Mandats-Basisordner anlegen (pro Agent identisch, zentral konfigurierbar)
    mkdir -p "$MANDATE_DIR"
    printf 'mandate_dir=%s\n' "$MANDATE_DIR" > "$DEST/.fee-config"
    register_mcp "$AGENT" "$DEST"
}

register_mcp() {
    # F.E.E. als MCP-Server beim Agenten eintragen (braucht nur python3).
    AGENT="$1"; SERVER="$2/mcp/fee_mcp.py"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "   (MCP übersprungen: python3 fehlt – Skills funktionieren trotzdem)"
        return 0
    fi
    case "$AGENT" in
        claude) command -v claude >/dev/null 2>&1 && {
                    claude mcp remove -s user fee >/dev/null 2>&1 || true  # darf fehlen
                    if claude mcp add -s user fee -- python3 "$SERVER" >/dev/null; then
                        echo "   MCP-Server 'fee' in Claude Code eingetragen"
                    else
                        echo "!! MCP-Eintrag in Claude Code fehlgeschlagen – von Hand: claude mcp add -s user fee -- python3 $SERVER" >&2
                    fi
                    return 0; } ;;
        codex)  command -v codex >/dev/null 2>&1 && {
                    codex mcp remove fee >/dev/null 2>&1 || true  # darf fehlen
                    if codex mcp add fee -- python3 "$SERVER" >/dev/null; then
                        echo "   MCP-Server 'fee' in Codex eingetragen"
                    else
                        echo "!! MCP-Eintrag in Codex fehlgeschlagen – von Hand: codex mcp add fee -- python3 $SERVER" >&2
                    fi
                    return 0; } ;;
    esac
    echo "   MCP von Hand eintragen ($AGENT): Befehl  python3 $SERVER"
}

setup_mandate_base() {
    mkdir -p "$MANDATE_DIR"
    echo ">> Mandaten-Basisordner: $MANDATE_DIR"
    if [ ! -f "$MANDATE_DIR/README.txt" ]; then
        cat > "$MANDATE_DIR/README.txt" <<'EOF'
F.E.E. Mandate – pro Mandat ein Ordner:
  JJJJ-MM-TT_<MANDATS-ID>_<ANZEIGENAME>/
  z. B. 2026-11-06_M-001_Herr_Mustermann/
      MANDAT.md   – Memory des Mandats (Vorlage: plugin memory/mmandate/vorlage-mandat.md)
      fristen.md  – Fristen des Mandats
      eingang/    – hochgeladene Original-Dokumente
      dokumente/  – OCR-verarbeitete Volltexte (Skill 16)
      notizen/    – Arbeitsnotizen
      1_<Rechtsgebiet>/ ... – Sachgebiete des Mandats
Fälle zusammenführen: Skill 14 (mandatsverwaltung) – Abschnitt "Mandate zusammenführen".
EOF
    fi
}

do_install() {
    if [ -n "${AGENT_TO_INSTALL:-}" ]; then
        install_agent "$AGENT_TO_INSTALL"
        WANT_AGENT="$AGENT_TO_INSTALL"
    fi
    fetch_repo
    if [ "$WANT_AGENT" = "all" ]; then
        TARGETS="hermes claude vibe codex cursor"
    elif [ -n "$WANT_AGENT" ]; then
        TARGETS="$WANT_AGENT"
    else
        TARGETS="$FOUND"
        if [ -z "$TARGETS" ]; then
            echo ">> Kein Agent erkannt (Hermes, Claude Code, Vibe, Codex, Cursor)."
            CHOSEN="$(choose_agent)"
            if [ -z "$CHOSEN" ]; then
                echo "!! Keine Auswahl. Installation mit: sh install.sh --agent <name>"
                exit 1
            fi
            install_agent "$CHOSEN"
            detect_agents
            TARGETS="$(echo "$FOUND" | tr -s ' ')"
            if [ -z "$TARGETS" ]; then
                echo ">> Agent wurde eingerichtet, aber noch nicht erkannt."
                echo "   ggf. neue Shell/Session noetig – installiere F.E.E. vorerst direkt:"
                TARGETS="$CHOSEN"
            fi
        fi
    fi
    for A in $TARGETS; do
        install_to_agent "$A"
    done
    setup_mandate_base
    echo ""
    echo "F.E.E. installiert. Nächste Schritte:"
    echo "  1. Agent neu starten, dann:  /fee <frage>"
    echo "  2. Erstes Mandat anlegen:    /mandant neu <slug>"
    echo "  3. Mandaten-Ordner:          $MANDATE_DIR"
    if [ "$INSTALL_DEPS" = "1" ]; then
        install_deps
    fi
}

do_update() {
    fetch_repo
    for A in hermes claude vibe codex cursor; do
        DEST="$(agent_dest "$A")"
        if [ -d "$DEST" ]; then
            echo ">> Aktualisiere $DEST"
            # bisherigen Mandaten-Ordner behalten (ohne --mandate-dir)
            OLD_DIR="$(sed -n 's/^mandate_dir=//p' "$DEST/.fee-config" 2>/dev/null || true)"
            [ "$MANDATE_DIR_SET" = "0" ] && [ -n "$OLD_DIR" ] && MANDATE_DIR="$OLD_DIR"
            copy_plugin "$DEST"
            printf 'mandate_dir=%s\n' "$MANDATE_DIR" > "$DEST/.fee-config"
            register_mcp "$A" "$DEST"
        fi
    done
    echo ">> Update fertig."
}

do_uninstall() {
    STAMP="$(date +%Y%m%d-%H%M%S)"
    for A in hermes claude vibe codex cursor; do
        DEST="$(agent_dest "$A")"
        if [ -d "$DEST" ]; then
            if [ -d "$DEST/memory" ]; then
                # Memory enthält Mandatsdaten -> sichern statt löschen
                BACKUP="$HOME/FEE-Backup/$STAMP-$A-memory"
                mkdir -p "$HOME/FEE-Backup"
                cp -Rp "$DEST/memory" "$BACKUP"
                chmod 700 "$HOME/FEE-Backup"
                echo ">> Memory/Mandate gesichert: $BACKUP"
            fi
            echo ">> Entferne $DEST"
            rm -rf "$DEST"
        fi
    done
    command -v claude >/dev/null 2>&1 && claude mcp remove -s user fee >/dev/null 2>&1 || true
    command -v codex  >/dev/null 2>&1 && codex mcp remove fee >/dev/null 2>&1 || true
    echo ">> F.E.E. entfernt. Mandaten-Ordner ($MANDATE_DIR) bleibt unangetastet."
}

# ---------------------------------------------------------------- Argumente

while [ $# -gt 0 ]; do
    case "$1" in
        --agent)       WANT_AGENT="$2"; shift 2 ;;
        --agent=*)     WANTAGENT="${1#*=}"; WANT_AGENT="$WANTAGENT"; shift ;;
        --deps)        INSTALL_DEPS=1; shift ;;
        --mandate-dir) MANDATE_DIR="$2"; MANDATE_DIR_SET=1; shift 2 ;;
        --update)      ACTION="update"; shift ;;
        --uninstall)   ACTION="uninstall"; shift ;;
        --install-agent) AGENT_TO_INSTALL="$2"; shift 2 ;;
        --list-agents)    ACTION="list"; shift ;;
        -h|--help)     sed -n '2,15p' "$0"; exit 0 ;;
        *) echo "Unbekannte Option: $1 (siehe --help)" >&2; exit 1 ;;
    esac
done

detect_distro
detect_agents

echo "F.E.E. – Fully Examine Everything"
echo "Distro : $DISTRO_PRETTY"
echo "Agenten: ${FOUND:-keine erkannt}"
echo ""

case "$ACTION" in
    install)   do_install ;;
    update)    do_update ;;
    uninstall) do_uninstall ;;
    list)      echo "Erkannte Agenten: ${FOUND:-keine}" ;;
esac

rm -rf "$TMPDIR_FEE"
