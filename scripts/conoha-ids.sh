#!/bin/bash
# ConoHa VPS (Ver.3.0) のフレーバーとイメージの一覧を表示する（up の入力 flavor / image に渡す名前を手元で調べる用）。
# 名前から ID への変換は、Terraform の中で OpenStack Provider のデータソースがやる。
#
#   conoha-ids.sh list
#
# 必要な環境変数: CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID
set -euo pipefail

# shellcheck source=scripts/conoha-api.sh
source "$(dirname "$0")/conoha-api.sh"

usage() {
  sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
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
