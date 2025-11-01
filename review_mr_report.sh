#!/bin/bash

TOKEN="$1"
PROJECT_IDS=("$4" "$5" "$6")
AFTER="$2T00:00:00Z"
BEFORE="$3T23:59:59Z"
PER_PAGE=100
OUTFILE="report.csv"

# Функция для расчёта рабочих часов между двумя датами
work_hours_between() {
  start="$1"
  end="$2"

  # unix timestamp
  start_ts=$(date -d "$start" +%s)
  end_ts=$(date -d "$end" +%s)

  total=0
  current=$start_ts

  while [ $current -lt $end_ts ]; do
    day=$(date -d "@$current" +%u)              # день недели (1=пн … 7=вс)
    day_start=$(date -d "$(date -d "@$current" +%Y-%m-%d) 08:30" +%s)
    day_end=$(date -d "$(date -d "@$current" +%Y-%m-%d) 17:30" +%s)

    if [ $day -lt 6 ]; then  # пн–пт
      work_start=$(( current > day_start ? current : day_start ))
      work_end=$(( end_ts < day_end ? end_ts : day_end ))

      if [ $work_start -lt $work_end ]; then
        total=$(( total + work_end - work_start ))
      fi
    fi

    # следующий день (00:00)
    current=$(date -d "$(date -d "@$current" +%Y-%m-%d) +1 day" +%s)
  done

  # Часы с 2 знаками после запятой (Excel: замена . на ,)
  awk -v seconds=$total 'BEGIN { printf "%.2f", seconds/3600 }' | sed 's/\./,/'
}

# Получаем количество страниц
process_project() {
local PROJECT_ID=$1
local TOTAL_PAGES=$(curl -sI --header "PRIVATE-TOKEN: $TOKEN" \
"https://gitlab.ic.ntcees.ru/api/v4/projects/$PROJECT_ID/merge_requests?state=merged&created_after=$AFTER&created_before=$BEFORE&per_page=$PER_PAGE" \
| grep -i "X-Total-Pages" | awk '{print $2}' | tr -d '\r')

for ((page=1; page<=TOTAL_PAGES; page++)); do
  # Получаем MR
  MRS=$(curl -s --header "PRIVATE-TOKEN: $TOKEN" \
  "https://gitlab.ic.ntcees.ru/api/v4/projects/$PROJECT_ID/merge_requests?state=merged&created_after=$AFTER&created_before=$BEFORE&per_page=$PER_PAGE&page=$page")

  echo "$MRS" | jq -c '.[]' | while read -r mr; do
    IID=$(echo "$mr" | jq -r '.iid')
    TITLE=$(echo "$mr" | jq -r '.title' | tr -d '\n' | tr ',' ' ')
    CREATED_RAW=$(echo "$mr" | jq -r '.created_at')
    MERGED_RAW=$(echo "$mr" | jq -r '.merged_at')
    CREATED=$(date -d "$CREATED_RAW" +"%Y-%m-%dT%H:%M:%S")
    MERGED=$(date -d "$MERGED_RAW" +"%Y-%m-%dT%H:%M:%S")
    AUTHOR=$(echo "$mr" | jq -r '.author.name')
    ASSIGNEE=$(echo "$mr" | jq -r '.assignee.name')
    REVIEWERS=$(echo "$mr" | jq -r '[.reviewers[]?.name] | join("; ")')
    HOURS=$(work_hours_between "$CREATED_RAW" "$MERGED_RAW")

    # Запись в CSV
    echo "$IID;\"$TITLE\";$CREATED;$MERGED;$HOURS;\"$AUTHOR\";\"$ASSIGNEE\";\"$REVIEWERS\"" >> "$OUTFILE"
  done
done
}

printf '\xEF\xBB\xBFMR_ID;Title;Created_At;Merged_At;Duration_Hours;Author;Assignee;Reviewers\n' > "$OUTFILE"

for PROJECT_ID in "${PROJECT_IDS[@]}"; do
  echo "Обрабатываю проект $PROJECT_ID..."
  process_project "$PROJECT_ID"

  #Разделитель между проектами
  echo "--------------------------------------------------" >> "$OUTFILE"
done

echo "Готово! Данные записаны в файл $OUTFILE"