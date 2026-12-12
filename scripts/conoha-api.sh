# shellcheck shell=bash
# ConoHa VPS (Ver.3.0) の API を curl で叩くスクリプトが source する共通部分。
#
# 必要な環境変数: CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID

# source した側で使う
# shellcheck disable=SC2034
{
  REGION="${CONOHAVPS_REGION:-c3j1}"
  IDENTITY="https://identity.${REGION}.conoha.io/v3"
  COMPUTE="https://compute.${REGION}.conoha.io/v2.1"
  IMAGE="https://image-service.${REGION}.conoha.io"
  VOLUME="https://block-storage.${REGION}.conoha.io/v3/${CONOHAVPS_TENANT_ID:-}"
  NETWORK="https://networking.${REGION}.conoha.io/v2.0"
}

get_token() {
  : "${CONOHAVPS_USER_ID:?}" "${CONOHAVPS_PASSWORD:?}" "${CONOHAVPS_TENANT_ID:?}"
  local token
  # パスワードをコマンドライン引数に出さないよう、リクエスト本文は標準入力で渡す
  token=$(jq -n \
    --arg user "$CONOHAVPS_USER_ID" \
    --arg pass "$CONOHAVPS_PASSWORD" \
    --arg tenant "$CONOHAVPS_TENANT_ID" \
    '{auth: {identity: {methods: ["password"], password: {user: {id: $user, password: $pass}}}, scope: {project: {id: $tenant}}}}' |
    curl -fsS -o /dev/null -D - -X POST \
      -H "Accept: application/json" -H "Content-Type: application/json" \
      -d @- "${IDENTITY}/auth/tokens" |
    tr -d '\r' | awk 'tolower($1) == "x-subject-token:" {print $2}')
  if [ -z "$token" ]; then
    echo "ConoHa の API トークンを取得できなかった" >&2
    exit 1
  fi
  echo "$token"
}
