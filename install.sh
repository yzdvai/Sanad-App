#!/bin/sh
# Installs Sanad.
# Mac: the app in ~/Applications, and the command "sanad". Linux: the command "sanad".
# Ollama, which runs the AI, is installed too if it is missing.
set -eu

fail() { echo "$1" >&2; exit 1; }
files="https://github.com/yzdvai/Sanad-App/releases/latest/download"

# All of it is inside a function, so a download that stops halfway runs nothing.
main() {
    new="$(mktemp -d)"
    bin="$HOME/.local/bin"
    case "$(uname -s)" in
        Darwin) mac ;;
        Linux) linux ;;
        *) fail "Sanad runs on a Mac or on Linux. On Windows, use WSL." ;;
    esac
}

mac() {
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Sanad needs macOS 14 or newer."
    if [ ! -d /Applications/Ollama.app ] && ! command -v ollama >/dev/null; then
        echo "Installing Ollama. It may ask for your Mac password."
        # Sanad starts it, without its window.
        curl -fsSL https://ollama.com/install.sh | OLLAMA_NO_START=1 sh
    fi
    echo "Installing Sanad."
    app="$HOME/Applications/Sanad.app"
    curl -fL --progress-bar -o "$new/Sanad.zip" "$files/Sanad.zip"
    ditto -x -k "$new/Sanad.zip" "$new"
    pkill -f "$app/Contents/MacOS/Sanad" || true
    mkdir -p "$HOME/Applications" "$bin"
    rm -rf "$app"
    mv "$new/Sanad.app" "$app"
    printf '#!/bin/sh\nexec "$HOME/Applications/Sanad.app/Contents/MacOS/Sanad" terminal "$@"\n' > "$bin/sanad"
    chmod +x "$bin/sanad"
    settings="$HOME/.zshrc"
    [ "${SHELL##*/}" != bash ] || settings="$HOME/.bash_profile"
    path "$settings"
    if open "$app" 2>/dev/null; then
        echo "Done. Sanad is open. Press the button there to download the AI model."
    else
        echo "Done. This Mac has no screen, so open a new Terminal window and type: sanad"
    fi
}

linux() {
    [ "$(uname -m)" = x86_64 ] || fail "The ready version is for 64-bit Intel and AMD computers. For others, see \"Build it yourself\"."
    if ! command -v ollama >/dev/null; then
        echo "Installing Ollama. It may ask for your password."
        curl -fsSL https://ollama.com/install.sh | sh
    fi
    echo "Installing Sanad."
    mkdir -p "$bin" "$HOME/.local/share/sanad"
    curl -fL --progress-bar -o "$new/sanad" "$files/sanad-linux"
    chmod +x "$new/sanad"
    mv "$new/sanad" "$HOME/.local/share/sanad/sanad"
    # Not every Linux keeps Ollama running, so the command starts it when it is needed.
    cat > "$bin/sanad" <<'END'
#!/bin/sh
up() { curl -fs --noproxy '*' http://127.0.0.1:11434/api/version >/dev/null 2>&1; }
if ! up; then
    setsid nohup ollama serve >/dev/null 2>&1 &
    n=0
    until up || [ "$n" -ge 30 ]; do sleep 1; n=$((n + 1)); done
fi
exec "$HOME/.local/share/sanad/sanad" "$@"
END
    chmod +x "$bin/sanad"
    path "$HOME/.profile"
    echo "Done. Open a new terminal and type: sanad"
}

# The command "sanad" is found in new terminals.
path() {
    grep -qs '\.local/bin' "$1" || printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$1"
}
main
