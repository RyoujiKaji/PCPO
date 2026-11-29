#!/bin/bash

# Параметры по умолчанию
BASE_URL=${1:-"http://localhost:30080"}
TOTAL_REQUESTS=${2:-10000}
CONCURRENCY=${3:-20}
TARGET_PATH=${4:-"/api/Tenant"}

FULL_URL="${BASE_URL}${TARGET_PATH}"
LOGIN_URL="${BASE_URL}/Auth/login"

echo "Генерация запросов"

# Получение токена авторизации
echo "Получаем токен авторизации..."
LOGIN_PAYLOAD='{"email":"test@test.com","password":"Test1234!"}'

# Делаем запрос и сохраняем ответ
RESPONSE=$(curl -s -X POST "$LOGIN_URL" \
  -H "Content-Type: application/json" \
  -d "$LOGIN_PAYLOAD")

TOKEN=$(echo "$RESPONSE" | grep -oP '"(token|accessToken)"\s*:\s*"\K[^"]+' | head -n 1)

# Проверка, удалось ли получить токен
if [ -z "$TOKEN" ] || [ "$TOKEN" == "null" ]; then
    echo "Не удалось получить токен!"
    exit 1
fi

# Генерация нагрузки
REQUESTS_PER_WORKER=$((TOTAL_REQUESTS / CONCURRENCY))

send_requests() {
    local worker_id=$1
    local count=$2
    local target_url=$3
    local auth_token=$4
    
    for ((i=1; i<=count; i++)); do
        curl -s -o /dev/null \
             -H "Authorization: Bearer $auth_token" \
             "$target_url" 
    done
}

echo "Запуск генерации нагрузки..."
START_TIME=$(date +%s)

# Запускаем потоки в фоне (&)
for ((w=1; w<=CONCURRENCY; w++)); do
    send_requests $w $REQUESTS_PER_WORKER "$FULL_URL" "$TOKEN" &
done

# Ждем завершения всех фоновых задач
wait

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

echo "Тестирование завершено за $DURATION сек."