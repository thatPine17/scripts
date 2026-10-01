#!/bin/bash
# ─── CONFIGURATION ─────────────────────────────────────────────────────────────

# Codec: Use "libx264" for compatibility, "libx265" for smaller size (but slower)
VIDEO_CODEC="libx265"

# CRF (Constant Rate Factor): Controls quality vs size
# Lower = better quality, larger file. Typical range:
# - 18 → near-lossless (big file)
# - 23 → good balance
# - 28 → aggressive compression
# - 30+ → low quality, tiny files
CRF=32

# Preset: Controls compression effort (not quality)
# Slower preset = smaller file, but longer processing
# Options (fast → slow): ultrafast, superfast, fast, medium, slow, slower, veryslow
PRESET="slow"

# 🔊 AUDIO CONTROL

# Audio codec: "aac" is widely compatible and efficient
AUDIO_CODEC="aac"

# Audio bitrate: Controls audio quality
# - 128k → high quality (music, podcasts)
# - 64k → good for speech
# - 48k or 32k → use only for aggressive compression or speech-only videos
AUDIO_BITRATE="48k"

# Set to "true" to remove audio completely (for silent videos)
REMOVE_AUDIO=false

# 📐 VIDEO RESIZE (Optional)

# Enable resizing? Set to "true" to scale down resolution (e.g. 720p → 480p)
ENABLE_RESIZE=true

# Target resolution if resizing. Use common values:
# - 854:480 → 480p
# - 640:360 → 360p
# - 426:240 → 240p
RESIZE_WIDTH=640
RESIZE_HEIGHT=360

# 🗑️ DELETE ORIGINAL AFTER COMPRESSION?
DELETE_ORIGINAL=false

# 📄 LOG SIZE SAVINGS?
ENABLE_LOG=true

# 🔔 ENABLE NOTIFICATIONS?
# Requires 'notify-send' (use `sudo dnf install libnotify`)
ENABLE_NOTIFY=true

# 📁 File type to compress (e.g., mp4, mkv, mov, webm)
EXT="mp4"

# ───────────────────────────────────────────────────────────────────────────────

TARGET_DIR="${1:-.}"  # Optional folder as first argument

echo "🎬 Starting compression in: $TARGET_DIR"
echo "📼 Codec: $VIDEO_CODEC | CRF: $CRF | Preset: $PRESET"
echo "🔊 Audio: $([ "$REMOVE_AUDIO" = true ] && echo 'Removed' || echo "$AUDIO_CODEC @$AUDIO_BITRATE")"
echo "📐 Resize: $([ "$ENABLE_RESIZE" = true ] && echo "${RESIZE_WIDTH}x${RESIZE_HEIGHT}" || echo "None")"

mkdir -p "$TARGET_DIR/compressed"

LOG_FILE="$TARGET_DIR/compression_log.txt"
if [ "$ENABLE_LOG" = true ]; then
    echo "📋 Compression log - $(date)" > "$LOG_FILE"
    echo "----------------------------------------" >> "$LOG_FILE"
fi

for file in "$TARGET_DIR"/*."$EXT"; do
    [ -f "$file" ] || continue

    filename=$(basename "$file")
    output="$TARGET_DIR/compressed/$filename"

    echo "➡️ Compressing: $filename"

    original_size=$(stat --printf="%s" "$file")

    # Build ffmpeg command dynamically
    ffmpeg_cmd=(ffmpeg -i "$file" -vcodec "$VIDEO_CODEC" -crf "$CRF" -preset "$PRESET" -hide_banner -loglevel info -stats -x265-params log-level=error)

    # Add audio or remove
    if [ "$REMOVE_AUDIO" = true ]; then
        ffmpeg_cmd+=(-an)
    else
        ffmpeg_cmd+=(-acodec "$AUDIO_CODEC" -b:a "$AUDIO_BITRATE")
    fi

    # Add resize if enabled
    if [ "$ENABLE_RESIZE" = true ]; then
        ffmpeg_cmd+=(-vf "scale=${RESIZE_WIDTH}:${RESIZE_HEIGHT}")
    fi

    ffmpeg_cmd+=(-y "$output")

    # Run ffmpeg
    "${ffmpeg_cmd[@]}"

    # Get new file size
    new_size=$(stat --printf="%s" "$output")

    # Log savings
    if [ "$ENABLE_LOG" = true ]; then
        saved_kb=$(( (original_size - new_size) / 1024 ))
        echo "$filename: $((original_size / 1024)) KB → $((new_size / 1024)) KB (saved $saved_kb KB)" >> "$LOG_FILE"
    fi

    # Delete original if enabled
    if [ "$DELETE_ORIGINAL" = true ]; then
        rm "$file"
        echo "🗑️ Deleted original: $filename"
    fi

    # Notify if enabled
    if [ "$ENABLE_NOTIFY" = true ] && command -v notify-send &>/dev/null; then
        notify-send "Compression Done" "✅ $filename"
    fi

    echo "✅ Done: $filename"
done

echo "🏁 All videos processed."
if [ "$ENABLE_LOG" = true ]; then
    echo "📄 Log saved at: $LOG_FILE"
fi
