#!/usr/bin/with-contenv bashio

# Get OS version from Supervisor API
bashio::log.info "Fetching OS info from Supervisor API..."
OS_INFO=$(curl -sf --connect-timeout 5 --max-time 10 -H "Authorization: Bearer ${SUPERVISOR_TOKEN}" \
    -H "Content-Type: application/json" \
    http://supervisor/os/info)
if [ -z "$OS_INFO" ]; then
  bashio::log.error "ERROR: Failed to fetch OS info from Supervisor API."
  exit 1
fi
OS_VERSION=$(echo "$OS_INFO" | jq -r '.data.version')
if [ -z "$OS_VERSION" ]; then
  bashio::log.error "ERROR: Failed to extract OS version from API response."
  exit 1
fi
bashio::log.info "OS Version: $OS_VERSION"
if (( $(echo "$OS_VERSION >= 16" | bc -l) )); then
    bashio::log.info "OS version >= 16, not setting ulimit. Current limits:"
    ulimit -n
else
    bashio::log.info "OS version < 16, setting ulimit"
    ulimit -n 524288
fi

until [ -e /var/run/avahi-daemon/socket ]; do sleep 1s; done
bashio::log.info "Preparing directories"
if [ ! -d /data/cups ]; then
    bashio::log.info "First run detected - copying default CUPS configuration to /data/cups"
    cp -v -R /etc/cups /data
else
    bashio::log.info "Existing CUPS configuration found in /data/cups - preserving it"
fi
rm -v -fR /etc/cups
ln -v -s /data/cups /etc/cups

# DHL label watcher: serial processing, oldest file first, archive only after CUPS completion.
(
  INBOX="/media/DHL_Etiketten"
  ARCHIVE="${INBOX}/gedruckt"
  STATE="/data/dhl-print-pending"
  QUEUE="DHL_Etikettendrucker"
  last_cleanup_day=""
  bashio::log.info "DHL label watcher started"
  mkdir -p "$ARCHIVE" || exit 1
  while true; do
    if [ -f "$STATE" ]; then
      IFS='|' read -r jobid filename < "$STATE"
      if [ -n "${jobid:-}" ] && [ -n "${filename:-}" ]; then
        if lpstat -W completed -o "$QUEUE" 2>/dev/null | grep -Fq "$jobid"; then
          source="$INBOX/$filename"
          target="$ARCHIVE/$filename"
          if [ -f "$source" ] && [ ! -e "$target" ]; then
            mv -- "$source" "$target" && rm -f "$STATE" && bashio::log.info "Archived printed label: $filename"
          elif [ -e "$target" ]; then
            bashio::log.error "Archive already contains $filename; pending state retained"
          else
            rm -f "$STATE"
          fi
        elif lpstat -W not-completed -o "$QUEUE" 2>/dev/null | grep -Fq "$jobid"; then
          sleep 5
          continue
        else
          bashio::log.error "CUPS state unknown for $jobid; will not resubmit to prevent duplicate printing"
          sleep 60
          continue
        fi
      fi
    fi

    today="$(date +%F)"
    if [ "$today" != "$last_cleanup_day" ]; then
      find "$ARCHIVE" -maxdepth 1 -type f -name 'DHL_*.pdf' -mmin +43200 -delete 2>/dev/null
      last_cleanup_day="$today"
    fi

    if lpstat -p "$QUEUE" >/dev/null 2>&1; then
      mapfile -t files < <(find "$INBOX" -maxdepth 1 -type f -name 'DHL_*.pdf' -printf '%T@ %p\n' 2>/dev/null | sort -n | cut -d' ' -f2-)
      for file in "${files[@]}"; do
        [ -f "$file" ] || continue
        filename="$(basename "$file")"
        target="$ARCHIVE/$filename"
        [ -e "$target" ] && { bashio::log.error "Archive collision for $filename; skipped"; continue; }
        size1="$(stat -c %s "$file" 2>/dev/null || echo 0)"
        sleep 3
        [ -f "$file" ] || continue
        size2="$(stat -c %s "$file" 2>/dev/null || echo 0)"
        [ "$size1" = "$size2" ] && [ "$size2" -gt 0 ] || continue
        output="$(lp -d "$QUEUE" "$file" 2>&1)" || { bashio::log.error "Submit failed for $filename: $output"; break; }
        jobid="$(printf '%s\n' "$output" | sed -n 's/.*request id is \([^ ]*\).*/\1/p')"
        [ -n "$jobid" ] || { bashio::log.error "No job ID for $filename; skipped"; break; }
        printf '%s|%s\n' "$jobid" "$filename" > "$STATE"
        bashio::log.info "Submitted $filename as $jobid"
        break
      done
    fi
    sleep 30
  done
) &

bashio::log.info "Starting CUPS server as CMD from S6"
cupsd -f
