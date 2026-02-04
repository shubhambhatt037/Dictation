-- Dictation Tool Configuration
-- Toggle mode: Press Cmd+Shift+D to start/stop recording

local dictation = {}

-- Configuration
dictation.isRecording = false
dictation.recordingTask = nil
dictation.audioFile = "/tmp/dictation_audio.wav"
dictation.whisperPath = os.getenv("HOME") .. "/.local/whisper.cpp/build/bin/whisper-cli"
dictation.modelPath = os.getenv("HOME") .. "/.local/whisper.cpp/models/ggml-small.en.bin"

-- Visual indicator
dictation.canvas = nil
dictation.pulseTimer = nil
dictation.pulsePhase = 0

-- Create the recording indicator
function dictation.createIndicator()
    local screen = hs.screen.mainScreen()
    local frame = screen:frame()

    -- Position: top center of screen
    local size = 120
    local x = frame.x + (frame.w - size) / 2
    local y = frame.y + 40

    dictation.canvas = hs.canvas.new({x = x, y = y, w = size, h = size})

    -- Outer glow circle (will pulse)
    dictation.canvas[1] = {
        type = "circle",
        center = {x = size/2, y = size/2},
        radius = 45,
        fillColor = {red = 1, green = 0.2, blue = 0.2, alpha = 0.3},
        strokeColor = {red = 1, green = 0.3, blue = 0.3, alpha = 0.5},
        strokeWidth = 2,
    }

    -- Inner circle (main indicator)
    dictation.canvas[2] = {
        type = "circle",
        center = {x = size/2, y = size/2},
        radius = 30,
        fillColor = {red = 1, green = 0.15, blue = 0.15, alpha = 0.9},
        strokeColor = {red = 1, green = 0.4, blue = 0.4, alpha = 1},
        strokeWidth = 3,
    }

    -- Microphone icon (text)
    dictation.canvas[3] = {
        type = "text",
        text = "🎤",
        textSize = 28,
        textAlignment = "center",
        frame = {x = 0, y = size/2 - 18, w = size, h = 40},
    }

    -- "Recording" text
    dictation.canvas[4] = {
        type = "text",
        text = "Recording...",
        textSize = 11,
        textColor = {white = 1, alpha = 0.9},
        textAlignment = "center",
        frame = {x = 0, y = size - 25, w = size, h = 20},
    }

    dictation.canvas:level(hs.canvas.windowLevels.overlay)
    dictation.canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
end

-- Pulse animation
function dictation.startPulse()
    dictation.pulsePhase = 0
    dictation.pulseTimer = hs.timer.doEvery(0.05, function()
        if not dictation.canvas then return end

        dictation.pulsePhase = dictation.pulsePhase + 0.15
        local pulse = (math.sin(dictation.pulsePhase) + 1) / 2  -- 0 to 1

        -- Pulse the outer glow
        local outerRadius = 35 + (pulse * 15)
        local outerAlpha = 0.2 + (pulse * 0.3)

        dictation.canvas[1].radius = outerRadius
        dictation.canvas[1].fillColor = {red = 1, green = 0.2, blue = 0.2, alpha = outerAlpha}

        -- Subtle pulse on inner circle
        local innerAlpha = 0.8 + (pulse * 0.2)
        dictation.canvas[2].fillColor = {red = 1, green = 0.15, blue = 0.15, alpha = innerAlpha}
    end)
end

function dictation.stopPulse()
    if dictation.pulseTimer then
        dictation.pulseTimer:stop()
        dictation.pulseTimer = nil
    end
end

-- Show indicator
function dictation.showIndicator()
    if not dictation.canvas then
        dictation.createIndicator()
    end
    dictation.canvas:show()
    dictation.startPulse()
end

-- Hide indicator
function dictation.hideIndicator()
    dictation.stopPulse()
    if dictation.canvas then
        dictation.canvas:hide()
    end
end

-- Show notification
function dictation.notify(message)
    hs.alert.show(message, 1.5)
end

-- Start recording
function dictation.startRecording()
    if dictation.isRecording then return end

    -- Remove old audio file
    os.remove(dictation.audioFile)

    dictation.isRecording = true
    dictation.showIndicator()

    -- Start sox recording directly (Hammerspoon manages the process)
    dictation.recordingTask = hs.task.new("/opt/homebrew/bin/sox", function(exitCode, stdOut, stdErr)
        -- Called when sox exits (either killed or error)
    end, {"-d", "-r", "16000", "-c", "1", "-b", "16", dictation.audioFile})

    if dictation.recordingTask then
        dictation.recordingTask:start()
    else
        dictation.notify("❌ Failed to start recording")
        dictation.hideIndicator()
        dictation.isRecording = false
    end
end

-- Stop recording and transcribe
function dictation.stopRecording()
    if not dictation.isRecording then return end

    dictation.isRecording = false
    dictation.hideIndicator()

    -- Stop the recording task
    if dictation.recordingTask and dictation.recordingTask:isRunning() then
        dictation.recordingTask:terminate()
    end
    dictation.recordingTask = nil

    -- Wait a moment for file to be written
    hs.timer.doAfter(0.2, function()
        dictation.transcribe()
    end)
end

-- Transcribe the audio
function dictation.transcribe()
    -- Check if audio file exists
    local f = io.open(dictation.audioFile, "r")
    if not f then
        dictation.notify("❌ No audio recorded")
        return
    end
    f:close()

    dictation.notify("⏳ Transcribing...")

    -- Run whisper
    local task = hs.task.new(dictation.whisperPath, function(exitCode, stdOut, stdErr)
        if exitCode == 0 and stdOut and #stdOut > 0 then
            -- Trim whitespace
            local text = stdOut:gsub("^%s*(.-)%s*$", "%1")

            if #text > 0 then
                -- Copy to clipboard
                hs.pasteboard.setContents(text)
                dictation.notify("✅ Copied!")

                -- Paste
                hs.timer.doAfter(0.1, function()
                    hs.eventtap.keyStroke({"cmd"}, "v")
                end)
            else
                dictation.notify("⚠️ No speech detected")
            end
        else
            dictation.notify("❌ Transcription failed")
            print("Whisper error:", stdErr)
        end

        -- Cleanup
        os.remove(dictation.audioFile)
    end, {"-m", dictation.modelPath, "-f", dictation.audioFile, "-l", "en", "-nt", "-np"})

    if task then
        task:start()
    else
        dictation.notify("❌ Failed to start transcription")
    end
end

-- Toggle recording
function dictation.toggle()
    if dictation.isRecording then
        dictation.stopRecording()
    else
        dictation.startRecording()
    end
end

-- Bind hotkey: Cmd+Shift+D to toggle
hs.hotkey.bind({"cmd", "shift"}, "D", function()
    dictation.toggle()
end)

-- Show ready message
hs.alert.show("🎤 Dictation ready (Cmd+Shift+D)", 2)
