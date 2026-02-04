#!/bin/bash

# install.sh - Install macOS Whisper Dictation Tool
# Run: bash install.sh

set -e

echo "🎤 Installing Whisper Dictation for macOS"
echo "=========================================="
echo ""

# Check for Apple Silicon
if [[ $(uname -m) != "arm64" ]]; then
    echo "⚠️  Warning: This is optimized for Apple Silicon (M1/M2/M3/M4)."
    echo "   Performance may vary on Intel Macs."
    echo ""
fi

# Check for Homebrew
if ! command -v brew &> /dev/null; then
    echo "❌ Homebrew not found."
    echo "   Please install from https://brew.sh"
    echo "   Then run this script again."
    exit 1
fi

echo "✅ Homebrew found"

# Check for Xcode CLI tools
if ! xcode-select -p &> /dev/null; then
    echo "📦 Installing Xcode Command Line Tools..."
    xcode-select --install
    echo ""
    echo "⏳ Please wait for Xcode CLI tools to install, then run this script again."
    exit 0
fi

echo "✅ Xcode CLI tools found"

# Install Hammerspoon
if [ ! -d "/Applications/Hammerspoon.app" ]; then
    echo "📦 Installing Hammerspoon..."
    brew install --cask hammerspoon
else
    echo "✅ Hammerspoon already installed"
fi

# Install sox
if ! command -v sox &> /dev/null; then
    echo "📦 Installing sox..."
    brew install sox
else
    echo "✅ Sox already installed"
fi

# Install cmake
if ! command -v cmake &> /dev/null; then
    echo "📦 Installing cmake..."
    brew install cmake
else
    echo "✅ CMake already installed"
fi

# Create directories
echo ""
echo "📁 Creating directories..."
mkdir -p ~/.local/bin
mkdir -p ~/.local/whisper.cpp
mkdir -p ~/.hammerspoon

# Clone and build whisper.cpp
echo ""
echo "🔨 Building whisper.cpp with Apple Silicon optimizations..."
echo "   (This may take a few minutes)"
echo ""

if [ ! -d ~/.local/whisper.cpp/.git ]; then
    git clone https://github.com/ggerganov/whisper.cpp.git ~/.local/whisper.cpp
fi

cd ~/.local/whisper.cpp
git pull --quiet

# Build with cmake (Metal GPU acceleration)
rm -rf build 2>/dev/null || true
SDK_PATH=$(xcrun --show-sdk-path)
export CXXFLAGS="-isysroot $SDK_PATH -I$SDK_PATH/usr/include/c++/v1"
export CFLAGS="-isysroot $SDK_PATH"

cmake -B build \
  -DGGML_METAL=ON \
  -DWHISPER_COREML=OFF \
  -DCMAKE_CXX_FLAGS="$CXXFLAGS" \
  -DCMAKE_C_FLAGS="$CFLAGS" \
  > /dev/null 2>&1

cmake --build build --config Release -j > /dev/null 2>&1

echo "✅ whisper.cpp built successfully"

# Download model
echo ""
echo "📥 Downloading Whisper model (small.en, ~466MB)..."
echo "   This may take a few minutes depending on your internet speed."
./models/download-ggml-model.sh small.en

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Copy Hammerspoon config
echo ""
echo "📝 Installing Hammerspoon configuration..."
if [ -f "$SCRIPT_DIR/hammerspoon/init.lua" ]; then
    cp "$SCRIPT_DIR/hammerspoon/init.lua" ~/.hammerspoon/init.lua
    echo "✅ Hammerspoon config installed"
else
    echo "⚠️  Hammerspoon config not found in repo. Please copy manually."
fi

# Success message
echo ""
echo "============================================"
echo "✅ Installation complete!"
echo "============================================"
echo ""
echo "📁 Files installed:"
echo "   • ~/.local/whisper.cpp/     (transcription engine)"
echo "   • ~/.hammerspoon/init.lua   (hotkey configuration)"
echo ""
echo "🚀 Next steps:"
echo ""
echo "   1. Open Hammerspoon from Applications"
echo "      → Grant Accessibility permission when prompted"
echo "      → Grant Microphone permission when prompted"
echo ""
echo "   2. Click Hammerspoon menubar icon → Reload Config"
echo ""
echo "   3. Start using! Press Cmd+Shift+D to record"
echo ""
echo "📖 Usage:"
echo "   • Press Cmd+Shift+D to start recording"
echo "   • Speak your message"
echo "   • Press Cmd+Shift+D again to transcribe"
echo "   • Text is automatically pasted!"
echo ""
echo "🐛 Troubleshooting:"
echo "   • Hotkey not working? → System Settings → Privacy & Security → Accessibility → Enable Hammerspoon"
echo "   • No audio? → System Settings → Privacy & Security → Microphone → Enable Hammerspoon"
echo ""
echo "⭐ If this helped you, please star the repo!"
echo ""
