terraform {
  required_version = ">= 1.5"

  required_providers {
    conohavps = {
      source  = "gmo-internet/conohavps"
      version = "0.1.0"
    }
  }
}

# 認証情報は環境変数 CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID で渡す
# （ワークフローでは同じ名前の Secrets から渡している）
provider "conohavps" {}
