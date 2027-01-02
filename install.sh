#!/bin/sh
# Installs Sanad.
# Mac: the app in ~/Applications, and the command "sanad". Linux: the command "sanad".
# The AI engine is inside. The AI model is downloaded by Sanad itself, the first time.
set -eu

fail() { echo "$1" >&2; exit 1; }
files="https://github.com/yzdvai/Sanad-App/releases/latest/download"

# A new release gets its files some minutes after it is published. Until then, this installs 1.0.
old() {
    echo "The new version is not ready yet, so this installs Sanad 1.0. Paste the line again later to update."
    curl -fsSL https://raw.githubusercontent.com/yzdvai/Sanad-App/v1.0/install.sh | sed "s#latest/download#download/v1.0#" | sh
    exit
}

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
    [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || fail "Sanad needs a Mac with an Apple chip (M1 or newer)."
    echo "Installing Sanad."
    app="$HOME/Applications/Sanad.app"
    curl -fL --progress-bar -o "$new/Sanad.zip" "$files/Sanad.zip" || old
    ditto -x -k "$new/Sanad.zip" "$new"
    [ -x "$new/Sanad.app/Contents/MacOS/sanad-engine" ] || old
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
    grep -q avx2 /proc/cpuinfo || fail "The ready version needs a processor with AVX2 (most computers since 2013). For others, see \"Build it yourself\"."
    echo "Installing Sanad."
    home="$HOME/.local/share/sanad"
    mkdir -p "$bin" "$home"
    curl -fL --progress-bar -o "$new/sanad.tar.gz" "$files/sanad-linux.tar.gz" || old
    tar -xzf "$new/sanad.tar.gz" -C "$new" sanad sanad-engine LICENSE-llama.cpp.txt
    mv "$new/sanad" "$new/sanad-engine" "$new/LICENSE-llama.cpp.txt" "$home/"
    rm -f "$bin/sanad"
    ln -s "$home/sanad" "$bin/sanad"
    path "$HOME/.profile"
    echo "Done. Open a new terminal and type: sanad"
}

# The command "sanad" is found in new terminals.
path() {
    grep -qs '\.local/bin' "$1" || printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$1"
}
main
