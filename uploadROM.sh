#!/usr/bin/env bash

work_dir=$(pwd)
source "$work_dir/functions.sh"

GDRIVE_REMOTE="gdrive"
GDRIVE_BASE_DIR="Xiaomi-Nothingsvn"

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

# Tự động dùng biến môi trường RCLONE_CONFIG (hoặc fallback sang $work_dir/rclone.conf nếu chưa set)
RCLONE_OPTS=(-v)
if [[ -z "$RCLONE_CONFIG" && -f "$work_dir/rclone.conf" ]]; then
    RCLONE_OPTS+=(--config="$work_dir/rclone.conf")
fi

# Nếu không tìm thấy remote tên "gdrive" thì tự lấy remote đầu tiên trong config
if ! rclone "${RCLONE_OPTS[@]}" listremotes | grep -qx "${GDRIVE_REMOTE}:"; then
    detected_remote=$(rclone "${RCLONE_OPTS[@]}" listremotes | head -n 1 | tr -d ':')
    if [[ -n "$detected_remote" ]]; then
        GDRIVE_REMOTE="$detected_remote"
    fi
fi

# Google Drive
GDRIVE_TARGET="${GDRIVE_REMOTE}:${GDRIVE_BASE_DIR}/${uploaddir}/${device_code}"

upload "Checking/Creating folder on Google Drive..."
rclone "${RCLONE_OPTS[@]}" mkdir "$GDRIVE_TARGET" || {
    upload "Error creating folder on Google Drive: $GDRIVE_TARGET"
    exit 1
}

upload "Uploading to Google Drive..."
rclone "${RCLONE_OPTS[@]}" copy "$output_file" "$GDRIVE_TARGET/" || {
    upload "Error uploading file to Google Drive: $output_file"
    exit 1
}

upload "Getting Google Drive share link..."
file_name=$(basename "$output_file")
gdrive_link=$(rclone "${RCLONE_OPTS[@]}" link "${GDRIVE_TARGET}/${file_name}" | grep -E '^https?://' | head -n 1 || true)

if [[ -n "$gdrive_link" ]]; then
    upload "Google Drive Link: $gdrive_link"
    echo "$gdrive_link" > "$work_dir/.gdrive_link"
else
    upload "Warning: Could not generate Google Drive link."
fi

upload "Clean Workflow.."
rm -rf "$work_dir/build"
if [[ "${SKIP_CLEAN_OUT:-false}" != "true" ]]; then
    rm -rf "$work_dir/out"
else
    rm -rf "$work_dir/out/${os_type}_${device_code}_${base_rom_code}"
fi

upload "Build ${os_type} for ${device_code} successful!"
