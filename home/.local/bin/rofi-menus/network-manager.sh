#!/bin/bash

# ┏━━━┳━━┳━┓┏━┳━━━┳┓╋╋┏━━┳━┓┏━┓
# ┗┓┏┓┣┫┣┫┃┗┛┃┃┏━━┫┃╋╋┗┫┣┻┓┗┛┏┛
# ╋┃┃┃┃┃┃┃┏┓┏┓┃┗━━┫┃╋╋╋┃┃╋┗┓┏┛
# ╋┃┃┃┃┃┃┃┃┃┃┃┃┏━━┫┃╋┏┓┃┃╋┏┛┗┓
# ┏┛┗┛┣┫┣┫┃┃┃┃┃┃╋╋┃┗━┛┣┫┣┳┛┏┓┗┓
# ┗━━━┻━━┻┛┗┛┗┻┛╋╋┗━━━┻━━┻━┛┗━┛
# The program was created by DIMFLIX
# Github: https://github.com/DIMFLIX


SESSION_TYPE="$XDG_SESSION_TYPE"
ENABLED_COLOR=""
DISABLED_COLOR=""
SIGNAL_ICONS=("󰤟 " "󰤢 " "󰤥 " "󰤨 ")
SECURED_SIGNAL_ICONS=("󰤡 " "󰤤 " "󰤧 " "󰤪 ")
WIFI_CONNECTED_ICON=" "
ETHERNET_CONNECTED_ICON=" "

get_status() {
    if nmcli -t -f TYPE,STATE device status | grep 'ethernet:connected' > /dev/null; then
        local status_icon="󰈀 "
        local status_color=$ENABLED_COLOR
    elif nmcli -t -f TYPE,STATE device status | grep 'wifi:connected' > /dev/null; then
        local wifi_info=$(nmcli --terse --fields "IN-USE,SIGNAL,SECURITY,SSID" device wifi list --rescan no | grep '\*')
        if [ -n "$wifi_info" ]; then
            IFS=: read -r in_use signal security ssid <<< "$wifi_info"
            local signal_icon="${SIGNAL_ICONS[3]}"
            local signal_level=$((signal / 25))
            
            if [[ "$signal_level" -lt "${#SIGNAL_ICONS[@]}" ]]; then
                signal_icon="${SIGNAL_ICONS[$signal_level]}"
            fi
            if [[ "$security" =~ WPA || "$security" =~ WEP ]]; then
                signal_icon="${SECURED_SIGNAL_ICONS[$signal_level]}"
            fi
            status_icon="$signal_icon"
            local status_color=$ENABLED_COLOR
        else
            status_icon=" "
            local status_color=$DISABLED_COLOR
        fi
    else
        local status_icon=" "
        local status_color=$DISABLED_COLOR
    fi

	if [[ -n "$status_color" ]]; then
	    if [[ "$SESSION_TYPE" == "wayland" ]]; then
	        echo "<span color=\"$status_color\">$status_icon</span>"
	    elif [[ "$SESSION_TYPE" == "x11" ]]; then
	        echo "%{F$status_color}$status_icon%{F-}"
	    fi
	else
	    echo "$status_icon"
	fi
}

# Split a terse nmcli row without treating escaped colons as separators.
split_nmcli_row() {
    local line=$1 value='' char i
    local -n fields_ref=$2
    fields_ref=()
    for ((i = 0; i < ${#line}; i++)); do
        char=${line:i:1}
        case $char in
            \\)
                ((i++))
                char=${line:i:1}
                [[ $char == \\ || $char == : ]] || return 1
                value+=$char
                ;;
            :)
                fields_ref+=("$value")
                value=''
                ;;
            *) value+=$char ;;
        esac
    done
    fields_ref+=("$value")
}

wifi_pick_row() {
    local count=$1 reply i status
    shift
    reply=$(rofi -dmenu -no-custom -format i "$@")
    status=$?
    # rofi exits 10 for -kb-custom-1 (Ctrl+R in the Wi-Fi list).
    (( status == 10 )) && return 10
    (( status == 0 )) || return 1
    for ((i = 0; i < count; i++)); do
        if [[ $reply == "$i" ]]; then
            printf '%s\n' "$i"
            return
        fi
    done
    return 1
}

wifi_apply() {
    local title=$1 message=$2 error
    shift 2
    if error=$(LC_ALL=C.UTF-8 nmcli "$@" 2>&1 >/dev/null); then
        notify-send -- "$title" "$message"
        return 0
    fi
    notify-send -- "Error" "${error:-NetworkManager command failed.}"
    return 1
}

wifi_saved_profile() {
    local ssid=$1 device=$2 in_use=$3
    local rows line uuid bound_device profile_device info index
    local -a fields candidates labels uuids choices
    local -A elsewhere=()
    if ! rows=$(LC_ALL=C.UTF-8 nmcli -t -e yes -f UUID,TYPE,DEVICE,NAME connection show 2>&1); then
        notify-send -- "Error" "${rows:-Unable to list saved connections.}"
        return 1
    fi
    while IFS= read -r line; do
        split_nmcli_row "$line" fields && (( ${#fields[@]} == 4 )) || continue
        [[ ${fields[1]} == 802-11-wireless ]] || continue
        uuid=${fields[0]}
        [[ $uuid =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]] || continue
        profile_device=${fields[2]}
        if [[ -n $profile_device && $profile_device != -- && $profile_device != "$device" ]]; then
            elsewhere[$uuid]=1
            continue
        fi
        [[ $in_use != '*' || $profile_device == "$device" ]] || continue

        # Read the setting itself, not the profile name. Get separate unescaped values.
        if ! info=$(LC_ALL=C.UTF-8 nmcli -e no -g connection.interface-name,802-11-wireless.ssid \
            connection show uuid "$uuid" 2>&1); then
            notify-send -- "Error" "${info:-Unable to read the saved Wi-Fi profile.}"
            return 1
        fi
        [[ $info == *$'\n'* && ${info#*$'\n'} == "$ssid" ]] || continue
        bound_device=${info%%$'\n'*}
        [[ -z $bound_device || $bound_device == -- || $bound_device == "$device" ]] || continue
        candidates+=("$uuid")
        labels+=("${fields[3]} ($uuid)")
    done <<< "$rows"

    # Exclude UUIDs that are also active on another adapter from the selection.
    for index in "${!candidates[@]}"; do
        uuid=${candidates[index]}
        [[ -z ${elsewhere[$uuid]} ]] || continue
        uuids+=("$uuid")
        choices+=("${labels[index]}")
    done
    case ${#uuids[@]} in
        0) return 0 ;;
        1) index=0 ;;
        *) index=$(printf '%s\n' "${choices[@]}" | wifi_pick_row "${#choices[@]}" -p "Wi-Fi profile: ") || return 1 ;;
    esac
    printf '%s\n' "${uuids[index]}"
}

wifi_is_active() {
    local ssid=$1 device=$2 rows line
    local -a fields
    if ! rows=$(LC_ALL=C.UTF-8 nmcli -t -e yes -f IN-USE,SSID device wifi list --rescan no ifname "$device" 2>&1); then
        notify-send -- "Error" "${rows:-Unable to check the active Wi-Fi network.}"
        return 2
    fi
    while IFS= read -r line; do
        split_nmcli_row "$line" fields && (( ${#fields[@]} == 2 )) || continue
        [[ ${fields[0]} == '*' && ${fields[1]} == "$ssid" ]] && return 0
    done <<< "$rows"
    return 1
}

wifi_connect_in_terminal() {
    local ssid=$1 device=$2 bssid=$3 message=$4 error before=0
    wifi_is_active "$ssid" "$device" || before=$?
    # nmtui connect opens the network list again, even though the user already
    # picked an AP here. Connect to that exact BSSID and let nmcli ask only for
    # the missing secrets (password, 802.1X identity).
    if ! error=$(kitty --class meowrch-wifi-password --title "Connect to $ssid ($device)" \
        -o remember_window_size=no \
        -o initial_window_width=420 \
        -o initial_window_height=140 \
        -e nmcli --ask device wifi connect "$bssid" ifname "$device" 2>&1 >/dev/null); then
        notify-send -- "Connection failed" "${error:-Could not connect to $ssid. Check the password and try again.}"
    elif [[ $before == 1 ]] && wifi_is_active "$ssid" "$device"; then
        notify-send -- "Connection Established" "$message"
    fi
}

manage_wifi() {
    local rows line ssid device bssid level icon formatted index action primary uuid message
    local multiple_devices=false
    local connect="󰸋  Connect" disconnect="  Disconnect" forget="  Forget" retry="󰸋  Retry in terminal"
    local refresh="󰑐  Refresh" rescan=auto status
    local -a fields ssids devices bssids security in_use choices

    # The first pass uses the cached list when it is still fresh. Picking
    # Refresh (or Ctrl+R) forces a new scan and reopens the same menu, so the
    # user does not have to leave and re-enter Manage Wi-Fi.
    while true; do
        fields=() ssids=() devices=() bssids=() security=() in_use=() choices=()
        multiple_devices=false
        if ! rows=$(LC_ALL=C.UTF-8 nmcli -t -e yes -f IN-USE,SIGNAL,SECURITY,DEVICE,BSSID,SSID \
            device wifi list --rescan "$rescan" 2>&1); then
            notify-send -- "Error" "${rows:-Unable to list Wi-Fi networks.}"
            return
        fi
        while IFS= read -r line; do
            split_nmcli_row "$line" fields && (( ${#fields[@]} == 6 )) || continue
            [[ -n ${fields[5]} && -n ${fields[3]} && ${fields[4]} =~ ^[[:xdigit:]]{2}(:[[:xdigit:]]{2}){5}$ ]] || continue
            [[ ${fields[1]} =~ ^(0|[1-9][0-9]?|100)$ ]] || continue
            level=$((fields[1] / 25))
            (( level > 3 )) && level=3
            icon=${SIGNAL_ICONS[level]}
            if [[ -n ${fields[2]} && ${fields[2]} != -- ]]; then
                icon=${SECURED_SIGNAL_ICONS[level]}
            fi
            formatted="$icon ${fields[5]}"
            [[ ${fields[0]} == '*' ]] && formatted="$WIFI_CONNECTED_ICON $formatted"
            choices+=("$formatted")
            in_use+=("${fields[0]}")
            security+=("${fields[2]}")
            [[ ${devices[0]:-${fields[3]}} != "${fields[3]}" ]] && multiple_devices=true
            devices+=("${fields[3]}")
            bssids+=("${fields[4]}")
            ssids+=("${fields[5]}")
        done <<< "$rows"
        (( ${#choices[@]} )) || return 0
        # Keep the connected network at the top; the rest stay in nmcli's
        # signal-strength order.
        local -a order=()
        local i
        for i in "${!ssids[@]}"; do
            [[ ${in_use[i]} == '*' ]] && order+=("$i")
        done
        for i in "${!ssids[@]}"; do
            [[ ${in_use[i]} == '*' ]] || order+=("$i")
        done
        if (( ${#order[@]} )); then
            local -a ordered_ssids=() ordered_devices=() ordered_bssids=()
            local -a ordered_security=() ordered_in_use=() ordered_choices=()
            for i in "${order[@]}"; do
                ordered_ssids+=("${ssids[i]}")
                ordered_devices+=("${devices[i]}")
                ordered_bssids+=("${bssids[i]}")
                ordered_security+=("${security[i]}")
                ordered_in_use+=("${in_use[i]}")
                ordered_choices+=("${choices[i]}")
            done
            ssids=("${ordered_ssids[@]}")
            devices=("${ordered_devices[@]}")
            bssids=("${ordered_bssids[@]}")
            security=("${ordered_security[@]}")
            in_use=("${ordered_in_use[@]}")
            choices=("${ordered_choices[@]}")
        fi
        if [[ $multiple_devices == true ]]; then
            for index in "${!choices[@]}"; do
                choices[index]+=" (${devices[index]})"
            done
        fi
        local -a menu_choices=("$refresh") menu_network=(-1)
        local selected_row=1 menu_index
        for i in "${!choices[@]}"; do
            menu_choices+=("${choices[i]}"); menu_network+=("$i")
        done
        # Keep the default on the first non-active network, so Enter does not
        # disconnect the current one.
        if [[ ${in_use[0]} == '*' && ${#choices[@]} -gt 1 ]]; then
            selected_row=2
        fi
        menu_index=$(printf '%s\n' "${menu_choices[@]}" | wifi_pick_row "${#menu_choices[@]}" \
            -i -selected-row "$selected_row" -p "Wi-Fi SSID (Ctrl+R = refresh): " -kb-custom-1 "ctrl+r")
        status=$?
        if (( status == 10 )); then
            rescan=yes
            continue
        elif (( status != 0 )); then
            return 0
        fi
        index=${menu_network[menu_index]}
        if (( index < 0 )); then
            rescan=yes
            continue
        fi
        break
    done
    ssid=${ssids[index]} device=${devices[index]} bssid=${bssids[index]}
    primary=$connect
    [[ ${in_use[index]} == '*' ]] && primary=$disconnect
    action=$(printf '%s\n' "$primary" "$forget" | rofi -dmenu -no-custom -p "Action: ") || return 0
    case $action in
        "$primary")
            if [[ $primary == "$disconnect" ]]; then
                wifi_is_active "$ssid" "$device" || return 0
                wifi_apply "Disconnected" "You have been disconnected from $ssid." device disconnect "$device"
                return
            fi
            message="You are now connected to the Wi-Fi network \"$ssid\"."
            uuid=$(wifi_saved_profile "$ssid" "$device" "${in_use[index]}") || return 0
            if [[ -n $uuid ]]; then
                wifi_apply "Connection Established" "$message" connection up uuid "$uuid" ifname "$device" ap "$bssid" && return
            elif [[ -z ${security[index]} || ${security[index]} == -- ]]; then
                # Pin the selected AP and adapter, even if the SSID looks like a MAC address.
                wifi_apply "Connection Established" "$message" device wifi connect "$bssid" ifname "$device" && return
            else
                wifi_connect_in_terminal "$ssid" "$device" "$bssid" "$message"
                return
            fi
            action=$(printf '%s\n' "$retry" "Cancel" | rofi -dmenu -no-custom -p "Connection failed: ") || return 0
            if [[ $action == "$retry" ]]; then
                wifi_connect_in_terminal "$ssid" "$device" "$bssid" "$message"
            fi
            ;;
        "$forget")
            uuid=$(wifi_saved_profile "$ssid" "$device" "${in_use[index]}") || return 0
            if [[ -n $uuid ]]; then
                wifi_apply "Forgotten" "The network $ssid has been forgotten." connection delete uuid "$uuid"
            else
                notify-send -- "Error" "No saved Wi-Fi profile for $ssid on $device."
            fi
            ;;
    esac
}

# Функция для управления Ethernet
manage_ethernet() {
    # Получаем список Ethernet устройств
    local eth_devices=$(nmcli device status | grep ethernet | awk '{print $1}')
    if [ -z "$eth_devices" ]; then
        notify-send "Error" "Ethernet device not found."
        return
    fi

    # Подготавливаем список для выбора
    local eth_list=""
    for dev in $eth_devices; do
        local dev_status=$(nmcli device status | grep "$dev" | awk '{print $3}')
        if [ "$dev_status" = "connected" ]; then
            eth_list+="$ETHERNET_CONNECTED_ICON$dev\n"
        else
            eth_list+="$dev\n"
        fi
    done

    # Позволяем пользователю выбрать устройство
    local chosen_device=$(echo -e "$eth_list" | rofi -dmenu -i -p "Select Ethernet device: ")

    if [ -z "$chosen_device" ]; then
        return
    fi

    # Получаем статус выбранного устройства
    chosen_device=$(echo $chosen_device | sed "s/$ETHERNET_CONNECTED_ICON//")
    local device_status=$(nmcli device status | grep "$chosen_device" | awk '{print $3}')

    # Выполняем действие в зависимости от статуса
    if [ "$device_status" = "connected" ]; then
        nmcli device disconnect "$chosen_device" && notify-send "Disconnected" "You have been disconnected from $chosen_device."
    elif [ "$device_status" = "disconnected" ]; then
        nmcli device connect "$chosen_device" && notify-send "Connected" "You are now connected to $chosen_device."
    else
        notify-send "Error" "Unable to determine the action for $chosen_device."
    fi
}

# Главное меню
main_menu() {
    ##==> Получаем необходимые аргументы
    ###############################################
    while [[ $# -gt 0 ]]; do
        case $1 in
            --status)
                status_mode=true
                shift
                ;;
            --enabled-color)
                ENABLED_COLOR="$2"
                shift 2
                ;;
            --disabled-color)
                DISABLED_COLOR="$2"
                shift 2
                ;;
            *)
                shift
                ;;
        esac
    done
	        
    if [[ $status_mode == true ]]; then
        get_status
        exit 1
    fi

    ##==> Если служба не запущена
    ###############################################
    if ! pgrep -x "NetworkManager" > /dev/null; then
        notify-send -- "Error" "NetworkManager is not running."
        return
    fi

    ##==> Получаем кнопки действий и функцианал для них
    #######################################################
    local wifi_status wifi_toggle wifi_toggle_command manage_wifi_btn
    if ! wifi_status=$(LC_ALL=C.UTF-8 nmcli -t -f WIFI general 2>&1); then
        notify-send -- "Error" "${wifi_status:-Unable to check the Wi-Fi radio.}"
        return
    fi
    if [[ $wifi_status == enabled ]]; then
        wifi_toggle="󱛅  Disable Wi-Fi"
        wifi_toggle_command="off"
        manage_wifi_btn="\n󱓥 Manage Wi-Fi"
    else
        wifi_toggle="󱚽  Enable Wi-Fi"
        wifi_toggle_command="on"
        manage_wifi_btn=""
    fi

    ##==> Выводим Rofi меню
    #######################################################
    local chosen_option
    chosen_option=$(echo -e "$wifi_toggle$manage_wifi_btn\n󱓥 Manage Ethernet" | rofi -dmenu -no-custom -p " Network Management: ") || return 0
    case $chosen_option in
        "$wifi_toggle")
            nmcli radio wifi $wifi_toggle_command
            ;;
        "󱓥 Manage Wi-Fi")
            manage_wifi
            ;;
        "󱓥 Manage Ethernet")
            manage_ethernet
            ;;
    esac
}

main_menu "$@"
