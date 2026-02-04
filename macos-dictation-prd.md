# PRD: macOS System-Wide Dictation Tool

## Overview

Build a macOS system-wide push-to-talk dictation tool that:
- Triggers via global hotkey (Hammerspoon)
- Records microphone input while hotkey is held
- Transcribes locally using whisper.cpp (optimized for Apple Silicon)
- Pastes transcribed text into the active application

**Target Platform:** macOS on Apple Silicon (M1/M2/M3/M4)

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        User Workflow                            │
├─────────────────────────────────────────────────────────────────┤
│  1. User holds hotkey (e.g., Right Option)                      │
│  2. Audio recording starts                                      │
│  3. User speaks                                                 │
│  4. User releases hotkey                                        │
│  5. Recording stops → whisper.cpp transcribes                   │
│  6. Text pasted into active app at cursor position              │
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│                      Components                                 │
├─────────────────────────────────────────────────────────────────┤
│  Hammerspoon (Lua)                                              │
│  ├── Global hotkey listener (keyDown/keyUp events)              │
│  ├── Visual recording indicator (menubar or overlay)           │
│  ├── Orchestrates recording start/stop                          │
│  └── Pastes result via hs.eventtap.keyStroke                    │
│                                                                 │
│  Sox/FFmpeg (Audio Recording)                                   │
│  └── Records mic → WAV file (16kHz, mono, 16-bit)              │
│                                                                 │
│  whisper.cpp (Transcription)                                    │
│  ├── Compiled with CoreML + Metal for Apple Silicon            │
│  ├── Uses base.en or small.en model                            │
│  └── Outputs plain text                                         │
│                                                                 │
│  Shell Script (Orchestrator)                                    │
│  └── Coordinates sox → whisper → clipboard                      │
└─────────────────────────────────────────────────────────────────┘
```

---

## Components to Build

### 1. whisper.cpp Setup

**Location:** `~/.local/whisper.cpp/`

**Build Instructions (Apple Silicon optimized):**

```bash
# Clone whisper.cpp
git clone https://github.com/ggerganov/whisper.cpp.git ~/.local/whisper.cpp
cd ~/.local/whisper.cpp

# Build with CoreML and Metal support for Apple Silicon
# This enables GPU acceleration on M-series chips
make clean
WHISPER_COREML=1 WHISPER_METAL=1 make -j

# Download model (choose one based on speed/accuracy tradeoff)
# base.en  - fastest, good accuracy for English (~142MB)
# small.en - better accuracy, still fast on M-series (~466MB)
# medium.en - best accuracy, slower (~1.5GB)
./models/download-ggml-model.sh small.en

# Optional: Generate CoreML model for even faster inference
# This step compiles the model specifically for Apple's Neural Engine
./models/generate-coreml-model.sh small.en
```

**Model Recommendation:** Using `small.en` - offers better accuracy while still being fast on Apple Silicon. Downgrade to `base.en` if you need faster performance.

---

### 2. Audio Recording Setup

**Dependencies:**
```bash
# Install sox for audio recording
brew install sox

# Alternative: ffmpeg (if user prefers)
brew install ffmpeg
```

**Recording Requirements:**
- Sample rate: 16000 Hz (whisper requirement)
- Channels: 1 (mono)
- Format: 16-bit PCM WAV
- Input: Default microphone

---

### 3. Shell Script: `~/.local/bin/dictate.sh`

```bash
#!/bin/bash

# dictate.sh - Record audio and transcribe with whisper.cpp
# Usage: 
#   dictate.sh start  - Begin recording
#   dictate.sh stop   - Stop recording and transcribe

set -e

# Configuration
WHISPER_DIR="$HOME/.local/whisper.cpp"
WHISPER_MODEL="$WHISPER_DIR/models/ggml-small.en.bin"
AUDIO_FILE="/tmp/dictation_audio.wav"
TEXT_FILE="/tmp/dictation_text.txt"
PID_FILE="/tmp/dictation_sox.pid"

# Whisper options
# -l en         : English language
# -nt           : No timestamps in output
# --no-prints   : Suppress progress output
# -f            : Output to file
WHISPER_OPTS="-l en -nt --no-prints"

start_recording() {
    # Kill any existing recording
    if [ -f "$PID_FILE" ]; then
        kill $(cat "$PID_FILE") 2>/dev/null || true
        rm -f "$PID_FILE"
    fi
    
    # Remove old files
    rm -f "$AUDIO_FILE" "$TEXT_FILE"
    
    # Start recording with sox
    # -d : default audio device
    # -r 16000 : 16kHz sample rate (whisper requirement)
    # -c 1 : mono
    # -b 16 : 16-bit
    sox -d -r 16000 -c 1 -b 16 "$AUDIO_FILE" &
    echo $! > "$PID_FILE"
    
    echo "Recording started..."
}

stop_recording() {
    if [ ! -f "$PID_FILE" ]; then
        echo "No recording in progress"
        exit 1
    fi
    
    # Stop recording
    kill $(cat "$PID_FILE") 2>/dev/null || true
    rm -f "$PID_FILE"
    
    # Small delay to ensure file is written
    sleep 0.1
    
    # Check if audio file exists and has content
    if [ ! -f "$AUDIO_FILE" ] || [ ! -s "$AUDIO_FILE" ]; then
        echo "No audio recorded"
        exit 1
    fi
    
    echo "Transcribing..."
    
    # Run whisper.cpp
    "$WHISPER_DIR/main" \
        -m "$WHISPER_MODEL" \
        $WHISPER_OPTS \
        -f "$AUDIO_FILE" \
        -of "$TEXT_FILE" \
        --output-txt
    
    # Read and output the transcription
    if [ -f "${TEXT_FILE}.txt" ]; then
        # Trim whitespace and output
        TRANSCRIPTION=$(cat "${TEXT_FILE}.txt" | tr -d '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        echo "$TRANSCRIPTION"
        
        # Copy to clipboard
        echo -n "$TRANSCRIPTION" | pbcopy
        
        # Cleanup
        rm -f "$AUDIO_FILE" "${TEXT_FILE}.txt"
    else
        echo "Transcription failed"
        exit 1
    fi
}

case "$1" in
    start)
        start_recording
        ;;
    stop)
        stop_recording
        ;;
    *)
        echo "Usage: $0 {start|stop}"
        exit 1
        ;;
esac
```

**Make executable:**
```bash
mkdir -p ~/.local/bin
chmod +x ~/.local/bin/dictate.sh
```

---

### 4. Hammerspoon Configuration: `~/.hammerspoon/init.lua`

```lua
-- Dictation Tool Configuration
-- Push-to-talk: Hold Right Option (or customize) to record, release to transcribe

local dictation = {}

-- Configuration
dictation.hotkey = "rightalt"  -- Change to your preferred key
dictation.scriptPath = os.getenv("HOME") .. "/.local/bin/dictate.sh"
dictation.isRecording = false
dictation.menubar = nil

-- Visual indicator setup
function dictation.setupMenubar()
    dictation.menubar = hs.menubar.new()
    dictation.menubar:setTitle("")
    dictation.menubar:removeFromMenuBar()
end

function dictation.showRecordingIndicator()
    if dictation.menubar then
        dictation.menubar:returnToMenuBar()
        dictation.menubar:setTitle("🔴 Recording...")
    end
end

function dictation.hideRecordingIndicator()
    if dictation.menubar then
        dictation.menubar:removeFromMenuBar()
    end
end

-- Optional: Show overlay notification instead of menubar
function dictation.showOverlay(message)
    hs.alert.show(message, {
        strokeWidth = 0,
        strokeColor = { white = 0, alpha = 0 },
        fillColor = { red = 0.1, green = 0.1, blue = 0.1, alpha = 0.9 },
        textColor = { white = 1, alpha = 1 },
        textSize = 24,
        radius = 10,
        fadeInDuration = 0.1,
        fadeOutDuration = 0.2,
        atScreenEdge = 1  -- Top of screen
    }, 1)
end

-- Start recording
function dictation.startRecording()
    if dictation.isRecording then return end
    
    dictation.isRecording = true
    dictation.showRecordingIndicator()
    -- dictation.showOverlay("🎤 Recording...")  -- Uncomment for overlay instead
    
    -- Start recording asynchronously
    hs.task.new(dictation.scriptPath, nil, {"start"}):start()
end

-- Stop recording and transcribe
function dictation.stopRecording()
    if not dictation.isRecording then return end
    
    dictation.isRecording = false
    dictation.hideRecordingIndicator()
    
    -- Stop recording and get transcription
    local task = hs.task.new(dictation.scriptPath, function(exitCode, stdOut, stdErr)
        if exitCode == 0 and stdOut and #stdOut > 0 then
            -- Trim the output
            local text = stdOut:gsub("^%s*(.-)%s*$", "%1")
            
            if #text > 0 then
                -- Small delay to ensure focus is correct
                hs.timer.doAfter(0.05, function()
                    -- Paste from clipboard (text was copied by the script)
                    hs.eventtap.keyStroke({"cmd"}, "v")
                end)
            end
        else
            dictation.showOverlay("❌ Transcription failed")
        end
    end, {"stop"})
    
    task:start()
end

-- Event tap for push-to-talk
dictation.eventTap = hs.eventtap.new({hs.eventtap.event.types.flagsChanged}, function(event)
    local flags = event:getFlags()
    local keyCode = event:getKeyCode()
    
    -- Right Option key code is 61
    -- Adjust this based on your chosen hotkey
    if keyCode == 61 then  -- Right Option
        if flags.alt then
            dictation.startRecording()
        else
            dictation.stopRecording()
        end
    end
    
    return false  -- Don't consume the event
end)

-- Alternative: Use specific key binding (not push-to-talk)
-- Uncomment below and comment out the eventTap if you prefer toggle mode
--[[
dictation.toggleHotkey = hs.hotkey.bind({"cmd", "shift"}, "D", function()
    if dictation.isRecording then
        dictation.stopRecording()
    else
        dictation.startRecording()
    end
end)
]]--

-- Initialize
function dictation.init()
    dictation.setupMenubar()
    dictation.eventTap:start()
    hs.alert.show("🎤 Dictation ready (hold Right Option)")
end

-- Start the dictation module
dictation.init()

-- Cleanup on reload
function dictation.cleanup()
    if dictation.eventTap then
        dictation.eventTap:stop()
    end
    if dictation.menubar then
        dictation.menubar:delete()
    end
end

-- Return module for potential external access
return dictation
```

---

## Installation Script: `install.sh`

Create a single installation script that sets everything up:

```bash
#!/bin/bash

# install.sh - Install macOS dictation tool
# Run: bash install.sh

set -e

echo "🎤 Installing macOS Dictation Tool"
echo "=================================="

# Check for Apple Silicon
if [[ $(uname -m) != "arm64" ]]; then
    echo "⚠️  Warning: This is optimized for Apple Silicon. Performance may vary on Intel."
fi

# Check for Homebrew
if ! command -v brew &> /dev/null; then
    echo "❌ Homebrew not found. Please install from https://brew.sh"
    exit 1
fi

# Check for Hammerspoon
if [ ! -d "/Applications/Hammerspoon.app" ]; then
    echo "📦 Installing Hammerspoon..."
    brew install --cask hammerspoon
fi

# Install sox
echo "📦 Installing sox..."
brew install sox

# Install whisper.cpp dependencies
echo "📦 Installing build dependencies..."
brew install cmake

# Create directories
mkdir -p ~/.local/bin
mkdir -p ~/.local/whisper.cpp
mkdir -p ~/.hammerspoon

# Clone and build whisper.cpp
echo "🔨 Building whisper.cpp with Apple Silicon optimizations..."
if [ ! -d ~/.local/whisper.cpp/.git ]; then
    git clone https://github.com/ggerganov/whisper.cpp.git ~/.local/whisper.cpp
fi

cd ~/.local/whisper.cpp
git pull
make clean
WHISPER_COREML=1 WHISPER_METAL=1 make -j

# Download model
echo "📥 Downloading whisper model (small.en)..."
./models/download-ggml-model.sh small.en

# Copy scripts
echo "📝 Installing scripts..."
# The dictate.sh script should be created separately or embedded here

# Verify installation
echo ""
echo "✅ Installation complete!"
echo ""
echo "Next steps:"
echo "1. Copy dictate.sh to ~/.local/bin/dictate.sh"
echo "2. Run: chmod +x ~/.local/bin/dictate.sh"
echo "3. Add the Lua config to ~/.hammerspoon/init.lua"
echo "4. Open Hammerspoon and reload config"
echo "5. Grant microphone permissions when prompted"
echo ""
echo "Usage: Hold Right Option key to record, release to transcribe"
```

---

## File Structure

```
~/.local/
├── bin/
│   └── dictate.sh              # Recording/transcription orchestrator
└── whisper.cpp/
    ├── main                    # Compiled whisper binary
    └── models/
        └── ggml-small.en.bin   # Whisper model

~/.hammerspoon/
└── init.lua                    # Hammerspoon configuration

/tmp/
├── dictation_audio.wav         # Temporary audio file
├── dictation_text.txt          # Temporary transcription
└── dictation_sox.pid           # Recording process PID
```

---

## Configuration Options

### Change Hotkey

In `init.lua`, modify the key code in the event tap:

| Key | Code |
|-----|------|
| Right Option | 61 |
| Right Command | 54 |
| Right Control | 62 |
| Right Shift | 60 |
| Caps Lock | 57 |
| Fn | 63 |

### Use Different Model

In `dictate.sh`, change `WHISPER_MODEL`:

```bash
# For faster performance (less accurate):
WHISPER_MODEL="$WHISPER_DIR/models/ggml-base.en.bin"

# For best accuracy (slowest):
WHISPER_MODEL="$WHISPER_DIR/models/ggml-medium.en.bin"
```

Download additional models:
```bash
./models/download-ggml-model.sh small.en
./models/download-ggml-model.sh medium.en
```

### Toggle Mode Instead of Push-to-Talk

In `init.lua`, comment out the `eventTap` section and uncomment the `toggleHotkey` section.

---

## Permissions Required

The first time you use this, macOS will prompt for:

1. **Microphone Access** - Required for audio recording
2. **Accessibility Access** - Required for Hammerspoon to:
   - Listen for global hotkeys
   - Simulate keyboard input (paste)

Grant these in System Settings → Privacy & Security.

---

## Troubleshooting

### "Recording started but no transcription"

1. Check microphone permissions
2. Test sox manually: `sox -d -r 16000 -c 1 test.wav`
3. Check whisper.cpp works: `~/.local/whisper.cpp/main -m ~/.local/whisper.cpp/models/ggml-base.en.bin -f test.wav`

### "Hotkey not working"

1. Ensure Hammerspoon has Accessibility permissions
2. Reload Hammerspoon config (click menubar icon → Reload Config)
3. Check Console.app for Hammerspoon errors

### "Transcription is slow"

1. Ensure you built with CoreML: `WHISPER_COREML=1`
2. Use the `base.en` model instead of larger ones
3. Check Activity Monitor - whisper should use GPU

### "Wrong text pasted"

1. Ensure the target app has focus when you release the hotkey
2. Increase the delay in `hs.timer.doAfter(0.05, ...)`

---

## Enhancements (Optional)

### Add Sound Effects

```lua
-- In init.lua
local startSound = hs.sound.getByFile("/System/Library/Sounds/Blow.aiff")
local stopSound = hs.sound.getByFile("/System/Library/Sounds/Glass.aiff")

function dictation.startRecording()
    startSound:play()
    -- ... rest of function
end
```

### Multi-Language Support

Remove the `-l en` flag from whisper options, or specify different language:

```bash
# In dictate.sh
WHISPER_OPTS="-l auto -nt --no-prints"  # Auto-detect
WHISPER_OPTS="-l es -nt --no-prints"    # Spanish
```

For multi-language, use a non-English model:
```bash
./models/download-ggml-model.sh base  # Multilingual base model
```

### Typing Simulation Instead of Paste

If some apps don't accept paste:

```lua
-- Type character by character (slower but more compatible)
for i = 1, #text do
    hs.eventtap.keyStrokes(text:sub(i, i))
end
```

---

## Testing Checklist

- [ ] whisper.cpp compiles successfully with CoreML/Metal
- [ ] Model downloads and loads
- [ ] sox records audio correctly
- [ ] Transcription produces accurate text
- [ ] Hammerspoon loads without errors
- [ ] Hotkey triggers recording
- [ ] Visual indicator shows during recording
- [ ] Text pastes into active application
- [ ] Works in various apps (Terminal, Safari, Notes, VS Code)
- [ ] Cleanup removes temp files

---

## Dependencies Summary

| Component | Source | Purpose |
|-----------|--------|---------|
| Hammerspoon | `brew install --cask hammerspoon` | Global hotkey, automation |
| sox | `brew install sox` | Audio recording |
| whisper.cpp | GitHub | Local transcription |
| Xcode CLI Tools | `xcode-select --install` | Build whisper.cpp |
| cmake | `brew install cmake` | Build whisper.cpp |

---

## Success Criteria

1. **Latency**: < 2 seconds from hotkey release to text appearing (for ~5 second recordings)
2. **Accuracy**: > 95% word accuracy for clear English speech
3. **Reliability**: Works consistently across apps
4. **Privacy**: All processing happens locally, no network requests
5. **Resource Usage**: Minimal battery/CPU impact when idle
