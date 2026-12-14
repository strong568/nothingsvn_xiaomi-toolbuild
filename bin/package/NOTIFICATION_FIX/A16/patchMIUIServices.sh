#!/usr/bin/env bash
set -e

work_dir=$(pwd)
source "$work_dir/functions.sh"
repS="python3 $work_dir/bin/strRep.py"
MAIN_FOLDER="${MAIN_FOLDER:-$work_dir/build/baserom/images}"
API_LEVEL="36"

if [[ ! -d "$work_dir/jar_temp" ]]; then
    mkdir -p "$work_dir/jar_temp"
fi

jar_util() {
    cd "$work_dir"

    # binary (API 36 cho Android 16, fallback API 35 nếu baksmali/smali cũ chưa hỗ trợ 36)
    if [[ "$3" == "fw" ]]; then
        bak="java -jar $work_dir/bin/apktool/baksmaliv2.jar d --api $API_LEVEL"
        sma="java -jar $work_dir/bin/apktool/smaliv2.jar a --api $API_LEVEL"
    fi

    if [[ "$1" == "d" ]]; then
        patch "$2"
        local src_jar="$MAIN_FOLDER/system_ext/framework/$2"
        if [[ -f "$src_jar" ]]; then
            rm -rf "$work_dir/jar_temp/$2.out" "$work_dir/jar_temp/$2"
            sudo cp "$src_jar" "$work_dir/jar_temp/$2"
            sudo chown "$(whoami):$(whoami)" "$work_dir/jar_temp/$2"
            unzip -q "$work_dir/jar_temp/$2" -d "$work_dir/jar_temp/$2.out" >/dev/null 2>&1
            if [[ -d "$work_dir/jar_temp/$2.out" ]]; then
                rm -f "$work_dir/jar_temp/$2"
                for dex in "$work_dir/jar_temp/$2.out"/*.dex; do
                    [ -e "$dex" ] || continue
                    if [[ -n "$4" && "$dex" == *"$4"* ]]; then
                        continue
                    fi
                    $bak "$dex" -o "${dex}.out" 2>/dev/null || \
                    java -jar "$work_dir/bin/apktool/baksmaliv2.jar" d --api 35 "$dex" -o "${dex}.out"
                    [[ -d "${dex}.out" ]] && rm -f "$dex"
                done
            fi
        else
            echo "[ERROR] Không tìm thấy $src_jar"
            return 1
        fi

    elif [[ "$1" == "a" ]]; then
        if [[ -d "$work_dir/jar_temp/$2.out" ]]; then
            cd "$work_dir/jar_temp/$2.out"
            for fld in ./*.out; do
                [ -d "$fld" ] || continue
                if [[ -n "$4" && "$fld" == *"$4"* ]]; then
                    continue
                fi
                local dex_out="${fld%.out}"
                $sma "$fld" -o "$dex_out" 2>/dev/null || \
                java -jar "$work_dir/bin/apktool/smaliv2.jar" a --api 35 "$fld" -o "$dex_out"
                [[ -f "$dex_out" ]] && rm -rf "$fld"
            done

            rm -f "$work_dir/jar_temp/$2_notal" "$work_dir/jar_temp/$2"
            7za a -tzip -mx=0 "$work_dir/jar_temp/$2_notal" ./* >/dev/null 2>&1
            zipalign -f 4 "$work_dir/jar_temp/$2_notal" "$work_dir/jar_temp/$2"

            if [[ -f "$work_dir/jar_temp/$2" ]]; then
                sudo cp -f "$work_dir/jar_temp/$2" "$MAIN_FOLDER/system_ext/framework/$2"
                sudo chmod 0644 "$MAIN_FOLDER/system_ext/framework/$2"
                patch "Success"
                rm -rf "$work_dir/jar_temp/$2.out" "$work_dir/jar_temp/$2_notal"
            else
                patch "Fail"
                return 1
            fi
        fi
    fi
}

find_and_replace() {
    local search="$1"
    local replace="$2"
    local base_dir="$work_dir/jar_temp/miui-services.jar.out"
    local files=(
        "ForceDarkAppListManager.smali"
        "SystemServerImpl.smali"
        "ActivityManagerServiceImpl.smali"
        "BroadcastQueueModernStubImpl.smali"
        "ProcessManagerService.smali"
        "ProcessSceneCleaner.smali"
        "JobServiceContextImpl.smali"
        "ActivitySecurityHelper.smali"
        "ProcessPolicy.smali"
        "VibratorManagerServiceImpl.smali"
        "TaskStubImpl.smali"
        "GreezeManagerService.smali"
    )

    for file in "${files[@]}"; do
        while IFS= read -r -d '' file_path; do
            if grep -q "$search" "$file_path"; then
                sed -i "s|$search|$replace|g" "$file_path"
            fi
        done < <(find "$base_dir" -type f -name "$file" -print0)
    done
}

patch_cn_model() {
    local p1="$1"
    [ -f "$p1" ] || return 0
    python3 - "$p1" <<'PY'
from pathlib import Path
import re, sys

p = Path(sys.argv[1])
lines = p.read_text(encoding="utf-8").splitlines()
pat = re.compile(r'^(\s*)sput-boolean\s+([vp]\d+),\s+Lcom/miui/server/greeze/PolicyManager;->CN_MODEL:Z(\s*.*)$')
out = []
changed = 0

for line in lines:
    m = pat.match(line)
    if m:
        indent, reg, suffix = m.groups()
        out.append(f"{indent}const/4 {reg}, 0x0")
        out.append(f"{indent}sput-boolean {reg}, Lcom/miui/server/greeze/PolicyManager;->CN_MODEL:Z{suffix}")
        changed += 1
    else:
        out.append(line)

if changed:
    p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
}

miui-services() {
    jar_util d "miui-services.jar" fw

    p1=$(find "$work_dir/jar_temp/miui-services.jar.out" -type f -name "PolicyManager.smali" | head -n 1)

    find_and_replace "Lmiui/os/Build;->IS_INTERNATIONAL_BUILD:Z" "Lmiui/os/Build;->IS_MIUI:Z"

    if [[ -n "$p1" ]]; then
        patch_cn_model "$p1"
    fi

    jar_util a "miui-services.jar" fw
}

if [[ ! -d "$work_dir/jar_temp" ]]; then
    mkdir -p "$work_dir/jar_temp"
fi

miui-services
