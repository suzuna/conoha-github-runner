#!/bin/bash
# ConoHa VPS (Ver.3.0) のフレーバーとイメージを、名前と ID で扱うためのスクリプト。
# 公式 Terraform Provider にデータソースがないので、名前から ID への変換をここでやる（runner-up で使う）。
#
#   conoha-ids.sh list                    フレーバーとイメージの一覧を表示（手元で名前を調べる用）
#   conoha-ids.sh resolve flavor <name>   フレーバー名から ID を出力
#   conoha-ids.sh resolve image <name>    イメージ名から ID を出力
#
# 必要な環境変数: CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID
set -euo pipefail

REGION="${CONOHAVPS_REGION:-c3j1}"
IDENTITY="https://identity.${REGION}.conoha.io/v3"
COMPUTE="https://compute.${REGION}.conoha.io/v2.1"
IMAGE="https://image-service.${REGION}.conoha.io"

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//' >&2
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

resolve() {
  local kind="$1" name="$2" token rows ids
  token=$(get_token)
  case "$kind" in
    flavor) rows=$(flavors "$token") ;;
    image) rows=$(images "$token") ;;
    *) usage ;;
  esac
  ids=$(awk -F'\t' -v n="$name" '$1 == n {print $2}' <<<"$rows")
  if [ "$(grep -c . <<<"$ids")" -ne 1 ]; then
    {
      echo "${kind} \"${name}\" がちょうど1件に決まらなかった。使える名前:"
      cut -f1 <<<"$rows" | sort -u | sed 's/^/  /'
    } >&2
    exit 1
  fi
  echo "$ids"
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
  resolve)
    [ $# -eq 3 ] || usage
    resolve "$2" "$3"
    ;;
  *) usage ;;
esac
