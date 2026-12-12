#!/bin/bash
# ConoHa VPS (Ver.3.0) のフレーバーとイメージの一覧を表示する（up の入力 flavor / image に渡す名前を手元で調べる用）。
# 名前から ID への変換は、Terraform の中で OpenStack Provider のデータソースがやる。
#
#   conoha-ids.sh list
#
# 必要な環境変数: CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID
set -euo pipefail

REGION="${CONOHAVPS_REGION:-c3j1}"
IDENTITY="https://identity.${REGION}.conoha.io/v3"
COMPUTE="https://compute.${REGION}.conoha.io/v2.1"
IMAGE="https://image-service.${REGION}.conoha.io"

usage() {
  sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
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

# name / id / vcpus / ram(MB) の TSV
flavors() {
  curl -fsS -H "Accept: application/json" -H "X-Auth-Token: $1" "${COMPUTE}/flavors/detail" |
    jq -r '.flavors[] | [.name, .id, .vcpus, .ram] | @tsv'
}

# name / id の TSV（公開されている Linux イメージ。ページをたどる）
images() {
  local path="/v2/images?limit=200&visibility=public&os_type=linux" body
  while [ -n "$path" ]; do
    body=$(curl -fsS -H "Accept: application/json" -H "X-Auth-Token: $1" "${IMAGE}${path}")
    jq -r '.images[] | [.name, .id] | @tsv' <<<"$body"
    path=$(jq -r '.next // empty' <<<"$body")
  done
}

case "${1:-}" in
  list)
    token=$(get_token)
    echo "# flavors (name / id / vcpus / ram MB)"
    flavors "$token" | sort
    echo
    echo "# images (name / id)"
    images "$token" | sort
    ;;
  *) usage ;;
esac
