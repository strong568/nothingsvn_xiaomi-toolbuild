#!/usr/bin/env bash

work_dir=$(pwd)
source "$work_dir/functions.sh"

GDRIVE_REMOTE="gdrive"
GDRIVE_BASE_DIR="Xiaomi-NothingsVN"

os_type=$(cat "$work_dir/bin/ddevice/os_type.txt")
base_rom_code=$(cat "$work_dir/bin/ddevice/base_rom_code.txt")
androidVER=$(cat "$work_dir/bin/ddevice/androidver.txt")
rom_os=$(cat "$work_dir/bin/ddevice/rom_os.txt")
regionTYPE=$(cat "$work_dir/bin/ddevice/device_type.txt")
device_code=$(cat "$work_dir/bin/ddevice/device_code.txt")
baserom_type=$(cat "$work_dir/bin/ddevice/romtype.txt")
device_f=$(cat "$work_dir/bin/ddevice/device_f.txt")

if [ "$1" == "setup" ]; then
  if [ -z "$2" ] || [ -z "$3" ] || [ -z "$4" ]; then
    echo "[ERROR] - Please provide rclone token and remote name"
    exit 1
  fi
  curl -s -o "$work_dir/rclone.conf" \
       -H "Authorization: token $2" \
       -H "Accept: application/vnd.github.v3.raw" \
       -L "https://api.github.com/repos/$3/contents/$4"
  exit 0
fi

if [[ $(git branch --show-current) == "beta" ]]; then
    status="Development"
else
    status="Official"
fi

if [[ $rom_os == "MIUI" ]]; then
    os_type="MIUI"
else
    os_type="HyperOS"
fi

repack "Compressing super.img"
zstd --rm "$work_dir/build/baserom/images/super.img" -o "$work_dir/build/baserom/images/super.img.zst" > /dev/null 2>&1

repack "Generating flashing script"
if [[ ${baserom_type} == 'payload' ]]; then
    mkdir -p "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/images/"
    mv -f "$work_dir/build/baserom/images/super.img.zst" "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/"
    mv -f "$work_dir/build/baserom/images/"*.img "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/images/"
elif [[ ${baserom_type} == 'br' ]]; then
    mkdir -p "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/images/"
    mv -f "$work_dir/build/baserom/firmware-update/"* "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/images/"
    mv -f "$work_dir/build/baserom/images/super.img.zst" "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/"
fi

# generate dynamic script
cp -rf "$work_dir/bin/script2flash/META-INF" "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/"
cp -rf "$work_dir/bin/script2flash/"*.bat "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/"
cp -rf "$work_dir/bin/script2flash/cust.img" "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/images/"
echo "$device_f" > "$work_dir/out/${os_type}_${device_code}_${base_rom_code}/META-INF/Data/DeviceCode"
repack "Done"

find "out/${os_type}_${device_code}_${base_rom_code}" | xargs touch
pushd "out/${os_type}_${device_code}_${base_rom_code}/" || exit 1
zip -r "${os_type}_${device_code}_${base_rom_code}.zip" ./*
mv "${os_type}_${device_code}_${base_rom_code}.zip" ../
popd || exit 1

hash=$(md5sum "out/${os_type}_${device_code}_${base_rom_code}.zip" | head -c 5)
output_file="out/${os_type}_${device_code}_${base_rom_code}_${hash}_${status}.zip"
mv "out/${os_type}_${device_code}_${base_rom_code}.zip" "$output_file"

repack "Build completed"
repack "Output: "
repack "$(pwd)/$output_file"

if [[ $rom_os == "MIUI" ]]; then
    uploaddir="MIUI"
else
    uploaddir="HyperOS"
fi

# Chuẩn hóa rclone config (hỗ trợ INI chuẩn, JSON token thuần, hoặc Base64)
RCLONE_CONF_FILE=""
append_optional_oauth_client() {
    local target="$1"
    if [[ -n "${RCLONE_CLIENT_ID:-}" && -n "${RCLONE_CLIENT_SECRET:-}" ]]; then
        cat >> "$target" <<EOF
client_id = ${RCLONE_CLIENT_ID}
client_secret = ${RCLONE_CLIENT_SECRET}
EOF
    fi
}

write_rclone_conf_from_data() {
    local raw_data="$1"
    local target="/tmp/rclone_runtime.conf"
    local clean_data
    clean_data=$(printf '%s' "$raw_data" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/./,$!d')
    [[ -z "$clean_data" ]] && return 1

    # 1. File rclone.conf chuẩn có section [ten_remote]
    if printf '%s\n' "$clean_data" | grep -qE '^\[[^]]+\]'; then
        printf '%s\n' "$clean_data" > "$target"
        chmod 600 "$target"
        RCLONE_CONF_FILE="$target"
        return 0
    fi

    # 2. Chỉ dán JSON token từ rclone authorize "drive"
    if [[ "$clean_data" == \{* ]]; then
        local compact_json
        compact_json=$(printf '%s' "$clean_data" | tr -d '\n\r')
        cat > "$target" <<EOF
[gdrive]
type = drive
scope = drive
token = ${compact_json}
EOF
        append_optional_oauth_client "$target"
        chmod 600 "$target"
        RCLONE_CONF_FILE="$target"
        return 0
    fi

    # 3. Chuỗi Base64 (mã hóa từ rclone.conf hoặc JSON token)
    local decoded
    decoded=$(printf '%s' "$clean_data" | tr -d '\n\r ' | base64 -d 2>/dev/null | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/./,$!d' || true)
    if printf '%s\n' "$decoded" | grep -qE '^\[[^]]+\]'; then
        printf '%s\n' "$decoded" > "$target"
        chmod 600 "$target"
        RCLONE_CONF_FILE="$target"
        return 0
    elif [[ "$decoded" == \{* ]]; then
        local compact_decoded
        compact_decoded=$(printf '%s' "$decoded" | tr -d '\n\r')
        cat > "$target" <<EOF
[gdrive]
type = drive
scope = drive
token = ${compact_decoded}
EOF
        append_optional_oauth_client "$target"
        chmod 600 "$target"
        RCLONE_CONF_FILE="$target"
        return 0
    fi

    return 1
}

# Tìm nguồn cấu hình rclone theo thứ tự ưu tiên
if [[ -n "${RCLONE_RAW_FILE:-}" && -s "$RCLONE_RAW_FILE" ]]; then
    write_rclone_conf_from_data "$(cat "$RCLONE_RAW_FILE")"
elif [[ -n "${RCLONE_CONFIG:-}" && -s "$RCLONE_CONFIG" ]]; then
    write_rclone_conf_from_data "$(cat "$RCLONE_CONFIG")"
elif [[ -n "${RCLONE_CONFIG_DATA:-}" ]]; then
    write_rclone_conf_from_data "$RCLONE_CONFIG_DATA"
elif [[ -n "${RCLONE_CONFIG:-}" ]]; then
    write_rclone_conf_from_data "$RCLONE_CONFIG"
fi

if [[ -z "$RCLONE_CONF_FILE" ]]; then
    for candidate in \
        "$work_dir/rclone.conf" \
        "/tmp/rclone_raw.secret" \
        "/tmp/rclone_gha.conf" \
        "$HOME/.config/rclone/rclone.conf" \
        "/home/runner/.config/rclone/rclone.conf" \
        "/root/.config/rclone/rclone.conf"; do
        if [[ -s "$candidate" ]]; then
            write_rclone_conf_from_data "$(cat "$candidate")" && break
        fi
    done
fi

GDRIVE_FAILED=false

if ! command -v rclone >/dev/null 2>&1; then
    upload "[ERROR] Chưa cài đặt rclone trên runner!"
    GDRIVE_FAILED=true
elif [[ -z "$RCLONE_CONF_FILE" ]]; then
    upload "[ERROR] Không tìm thấy cấu hình rclone hợp lệ! Hãy kiểm tra Repository Secret 'RCLONE_CONFIG'."
    GDRIVE_FAILED=true
else
    RCLONE_BASE_OPTS=(
        -v
        --config="$RCLONE_CONF_FILE"
        --tpslimit=2
        --drive-pacer-min-sleep=500ms
        --drive-pacer-burst=5
        --retries=5
        --retries-sleep=20s
        --low-level-retries=10
        --contimeout=60s
        --timeout=5m
    )
    RCLONE_UPLOAD_OPTS=(
        "${RCLONE_BASE_OPTS[@]}"
        --transfers=1
        --drive-chunk-size=128M
        --stats=30s
    )

    list_output=$(rclone --config="$RCLONE_CONF_FILE" listremotes 2>&1)
    list_rc=$?

    if [[ "$list_rc" -ne 0 ]]; then
        upload "[ERROR] Lỗi khi đọc file rclone config: $list_output"
        GDRIVE_FAILED=true
    else
        available_remotes=$(printf '%s\n' "$list_output" | tr -d '\r' | sed '/^[[:space:]]*$/d')
        upload "Detected rclone remotes: ${available_remotes:-<none>}"

        if [[ -z "$available_remotes" ]]; then
            upload "[ERROR] File rclone config không chứa remote nào hợp lệ."
            GDRIVE_FAILED=true
        else
            if ! printf '%s\n' "$available_remotes" | grep -qx "${GDRIVE_REMOTE}:"; then
                GDRIVE_REMOTE=$(printf '%s\n' "$available_remotes" | head -n 1 | tr -d ':')
            fi

            GDRIVE_TARGET="${GDRIVE_REMOTE}:${GDRIVE_BASE_DIR}/${uploaddir}/${device_code}"

            upload "Checking/Creating folder on Google Drive ($GDRIVE_TARGET)..."
            if ! rclone "${RCLONE_BASE_OPTS[@]}" mkdir "$GDRIVE_TARGET"; then
                upload "Error creating folder on Google Drive: $GDRIVE_TARGET"
                GDRIVE_FAILED=true
            fi

            if [[ "$GDRIVE_FAILED" != "true" ]]; then
                upload_ok=false
                for attempt in 1 2; do
                    upload "Uploading to Google Drive (attempt ${attempt}/2)..."
                    if rclone "${RCLONE_UPLOAD_OPTS[@]}" copy "$output_file" "$GDRIVE_TARGET/"; then
                        upload_ok=true
                        break
                    fi
                    if [[ "$attempt" -lt 2 ]]; then
                        upload "Upload failed (HTTP 429 hoặc lỗi mạng tạm thời). Chờ 60s rồi thử lại..."
                        sleep 60
                    fi
                done

                if [[ "$upload_ok" != "true" ]]; then
                    upload "Error uploading file to Google Drive: $output_file"
                    GDRIVE_FAILED=true
                fi
            fi

            if [[ "$GDRIVE_FAILED" != "true" ]]; then
                upload "Getting Google Drive share link..."
                file_name=$(basename "$output_file")
                gdrive_link=$(rclone "${RCLONE_BASE_OPTS[@]}" link "${GDRIVE_TARGET}/${file_name}" | grep -E '^https?://' | head -n 1 || true)

                if [[ -n "$gdrive_link" ]]; then
                    upload "Google Drive Link: $gdrive_link"
                    echo "$gdrive_link" > "$work_dir/.gdrive_link"
                else
                    upload "Warning: Could not generate Google Drive link."
                fi
            fi
        fi
    fi
fi

upload "Clean Workflow.."
rm -rf "$work_dir/build" /tmp/rclone_runtime.conf
if [[ "${SKIP_CLEAN_OUT:-false}" != "true" ]]; then
    rm -rf "$work_dir/out"
else
    rm -rf "$work_dir/out/${os_type}_${device_code}_${base_rom_code}"
fi

if [[ "$GDRIVE_FAILED" == "true" && "${ALLOW_GDRIVE_FAIL:-false}" != "true" ]]; then
    exit 1
fi

upload "Build ${os_type} for ${device_code} finished!"
