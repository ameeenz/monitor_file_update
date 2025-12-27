#!/bin/bash
REMOTE_USER="SOME_REMOTEUSER"
REMOTE_HOST="YOUR_DESTINATION"
LOG_FILE_PATH="YOUR_LOG_DESTINATION"

TODAY_YMD_LOCAL=$(date +%Y%m%d)
LOG_FILE="${LOG_FILE_PATH}/${REMOTE_HOST}_${TODAY_YMD_LOCAL}.log"

echo "--- beginning of monitoring process of $REMOTE_HOST on $(date) ---" > "$LOG_FILE"
echo >> "$LOG_FILE"

SSH_CMD="ssh -T -o BatchMode=yes ${REMOTE_USER}@${REMOTE_HOST}"
$SSH_CMD << 'EOF' >> "$LOG_FILE" 2>&1

export LANG=C

check_directory_aggregate() {
    local dir_path="$1"
    local date_pattern="$2"
    echo "--- Aggregate Check: $dir_path ---"
    local file_stats
    file_stats=$(find "$dir_path" -maxdepth 1 -type f -name "$date_pattern" -printf '%s\n' 2>/dev/null)
    if [ -z "$file_stats" ]; then
        echo "FILES_FOR_TODAY_COUNT: 0"
        echo "FILES_FOR_TODAY_TOTAL_SIZE: 0 B"
    else
        local count=0
        local total_size=0
        while IFS= read -r size; do
            total_size=$((total_size + size))
            count=$((count + 1))
        done <<< "$file_stats"
        echo "FILES_FOR_TODAY_COUNT: $count"
        if (( total_size > 1048576 )); then
            echo "FILES_FOR_TODAY_TOTAL_SIZE: $((total_size / 1048576)) MB"
        elif (( total_size > 1024 )); then
            echo "FILES_FOR_TODAY_TOTAL_SIZE: $((total_size / 1024)) KB"
        else echo "FILES_FOR_TODAY_TOTAL_SIZE: $total_size B"; fi
    fi
    echo "--------------------------------------------------"
    echo
}

check_directory() {
    local dir_path="$1"
    local date_pattern="$2"
    local special_check_type="$3"

    echo "--- Directory Check: $dir_path ($date_pattern) ---"
    local TODAY_YMD=$(date +%Y%m%d)
    local YESTERDAY_YMD=$(date -d "yesterday" +%Y%m%d)
    local NOW_EPOCH=$(date +%s)

    local file_list
    file_list=$(find "$dir_path" -maxdepth 1 -type f -name "$date_pattern" -printf '%p\n%T@\n%s\n' 2>/dev/null)

    if [ -z "$file_list" ]; then
        echo "FILE_FOR_TODAY_EXISTS: 0"
        local latest_file_info
        latest_file_info=$(find "$dir_path" -maxdepth 1 -type f -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -n 1)
        if [ -z "$latest_file_info" ]; then
            echo "LATEST_FILE_INFO: Directory is empty or inaccessible."
        else
            local latest_file_path=$(echo "$latest_file_info" | cut -d' ' -f2-)
            echo "LATEST_FILE_INFO: $(basename "$latest_file_path") (Last Modified: $(stat -c %y "$latest_file_path"))"
        fi
    else
        echo "FILE_FOR_TODAY_EXISTS: 1"
        local file_found_in_range=0
        while IFS= read -r filepath; do
            IFS= read -r mod_epoch_float
            IFS= read -r size_bytes
            local mod_epoch=${mod_epoch_float%.*}
            local filename=$(basename "$filepath")
            
            if [[ "$special_check_type" == "sales_third" || "$special_check_type" == "sales_parts" ]]; then
                local time_part=$(echo "$filename" | grep -oE 'T[0-9]{6}' | cut -c 2-)
                if [ -n "$time_part" ] && (( 10#$time_part > 13000 )); then continue; fi
            fi
            
            file_found_in_range=1
            echo "  File: $filename"
            local is_updated=0
            if (( (NOW_EPOCH - mod_epoch) < 86400 )); then is_updated=1; fi
            echo "    IS_UPDATED (Mod < 24h): $is_updated"
            
            if [[ "$special_check_type" == "sales_third" || "$special_check_type" == "sales_parts" ]]; then
                local fail_under_2k=0
                if (( size_bytes < 2048 )); then fail_under_2k=1; fi
                
                local yesterday_size="N/A"
                local size_check_msg="N/A (Could not find corresponding yesterday file)"
                
                # logic of finding yesterday file only for this directory
                local base_pattern=""
                if [[ "$filename" == *"Part1"* ]]; then base_pattern="Part1"; fi
                if [[ "$filename" == *"Part2"* ]]; then base_pattern="Part2"; fi
                if [[ "$filename" == *"2024Third"* ]]; then base_pattern="2024Third"; fi

                if [ -n "$base_pattern" ]; then
                    # search for afile with exact pattern and yesterday date
                    local yesterday_files=$(find "$dir_path" -maxdepth 1 -type f -name "*${base_pattern}*${YESTERDAY_YMD}T*" 2>/dev/null)
		    # time filteration for yesterday (upto 01:30)
                    local valid_yesterday_file=""
                    while IFS= read -r yfile; do
                        [ -z "$yfile" ] && continue
                        local ytime=$(echo "$(basename "$yfile")" | grep -oE 'T[0-9]{6}' | cut -c 2-)
                        if [ -n "$ytime" ] && (( 10#$ytime <= 13000 )); then
                            valid_yesterday_file="$yfile"
                            break
                        fi
                    done <<< "$yesterday_files"

                    if [ -n "$valid_yesterday_file" ]; then
                        local y_size=$(stat -c %s "$valid_yesterday_file")
                        local is_smaller=0
                        if (( size_bytes < y_size )); then is_smaller=1; fi
                        size_check_msg="Today: $size_bytes, Yesterday: $y_size | IS_SMALLER_THAN_YESTERDAY (FAIL IF 1): $is_smaller"
                    fi
                fi
                echo "    SPECIAL_SALES_CHECK (FAIL IF 1):"
                echo "      IS_UNDER_2KB (FAIL): $fail_under_2k"
                echo "      SIZE_VS_YESTERDAY: $size_check_msg"
            else
                local is_small=0
                if (( size_bytes < 2048 )); then is_small=1; fi
                echo "    IS_SMALL (< 2KB): $is_small"
            fi
        done <<< "$file_list"
        if (( file_found_in_range == 0 )); then
             echo "INFO: Files found for today, but NONE were in the required time range (00:00-01:30)."
        fi
    fi
    echo "--------------------------------------------------"
    echo
}

check_irregular_directory() {
    local dir_path="$1"
    echo "--- Irregular Directory Check: $dir_path ---"
    local latest_file_info=$(find "$dir_path" -maxdepth 1 -type f -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -n 1)
    if [ -z "$latest_file_info" ]; then
        echo "LATEST_FILE_INFO: Directory is empty or inaccessible."
    else
        local latest_file_path=$(echo "$latest_file_info" | cut -d' ' -f2-)
        echo "LATEST_FILE_INFO: $(basename "$latest_file_path") (Last Modified: $(stat -c %y "$latest_file_path"))"
    fi
    echo "--------------------------------------------------"
    echo
}

TODAY_YMD=$(date +%Y%m%d)
YESTERDAY_YMD=$(date -d "yesterday" +%Y%m%d)
TODAY_Y_M_D=$(date +%Y_%m_%d)

check_directory "/YOUR_REMOTE_DESTINATION_TARGET" "*${TODAY_YMD}T*" "none"

check_directory_aggregate "/YOUR_REMOTE_DESTINATION_TARGET" "*${TODAY_YMD}T*"

# using yesterday date only for this directory
check_directory "/YOUR_REMOTE_DESTINATION_TARGET" "*${YESTERDAY_YMD}T*" "none"

check_irregular_directory "/YOUR_REMOTE_DESTINATION_TARGET"
check_irregular_directory "/YOUR_REMOTE_DESTINATION_TARGET"

check_directory "/YOUR_REMOTE_DESTINATION_TARGET" "YOUR_SPECIFIC_FILE_NAME_TO MONITOR*${TODAY_YMD}T*" "YOUR_FILTER_NAME"
# optimizing part1 and part2 file for detecting
check_directory "/YOUR_REMOTE_DESTINATION_TARGET" "YOUR_SPECIFIC_FILE_NAME_TO MONITOR_Part1*${TODAY_YMD}T*" "YOUR_FILTER_NAME"
check_directory "/YOUR_REMOTE_DESTINATION_TARGET" "YOUR_SPECIFIC_FILE_NAME_TO MONITOR_Part2*${TODAY_YMD}T*" "YOUR_FILTER_NAME"


echo "--- end of script execution---"
EOF
echo >> "$LOG_FILE"
echo "--- date check $(date) is completed ---" >> "$LOG_FILE"

