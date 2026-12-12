#!/bin/bash
# runner-up で作った名前のサーバー・ブートボリューム・セキュリティグループが ConoHa に残っていれば、
# 1つにつき「種類 / 名前 / ID / 状態」の TSV を1行出す。何もなければ何も出さない。
# runner-down が destroy の前後に呼ぶ（state に載らなかったものも、名前で見つける）。
#
#   conoha-leftovers.sh <name>
#
# 必要な環境変数: CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID
set -euo pipefail

# shellcheck source=scripts/conoha-api.sh
source "$(dirname "$0")/conoha-api.sh"

name="${1:?usage: conoha-leftovers.sh <name>}"
token=$(get_token)

# サーバーの名前（instance_name_tag）は Nova の name ではなくメタデータに入るので、全部取ってから選ぶ（ページをたどる）
url="${COMPUTE}/servers/detail"
while [ -n "$url" ]; do
  body=$(curl -fsS -H "Accept: application/json" -H "X-Auth-Token: $token" "$url")
  jq -r --arg name "$name" '.servers[]
    | select(.metadata.instance_name_tag == $name)
    | ["server", $name, .id, .status] | @tsv' <<<"$body"
  url=$(jq -r '(.servers_links // [])[] | select(.rel == "next") | .href' <<<"$body")
done

# ボリュームは name で絞れる。念のため完全一致でも選ぶ（名前は英数字とハイフンだけなので、URL エンコードは要らない）
curl -fsS -H "Accept: application/json" -H "X-Auth-Token: $token" "${VOLUME}/volumes/detail?name=${name}-boot" |
  jq -r --arg name "${name}-boot" '.volumes[]
    | select(.name == $name)
    | ["volume", $name, .id, .status] | @tsv'

# セキュリティグループは、name で絞れるとはドキュメントに書いていないので、全部取ってから完全一致で選ぶ
curl -fsS -H "Accept: application/json" -H "X-Auth-Token: $token" "${NETWORK}/security-groups" |
  jq -r --arg name "$name" '.security_groups[]
    | select(.name == $name)
    | ["securitygroup", $name, .id, ""] | @tsv'
