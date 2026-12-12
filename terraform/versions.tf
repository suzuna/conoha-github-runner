terraform {
  required_version = ">= 1.5"

  required_providers {
    conohavps = {
      source  = "gmo-internet/conohavps"
      version = "0.1.0"
    }
    # 公式 Provider にデータソースがないので、フレーバーとイメージの名前を ID に直すためだけに使う
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "3.5.1"
    }
  }
}

# 認証情報は環境変数 CONOHAVPS_USER_ID / CONOHAVPS_PASSWORD / CONOHAVPS_TENANT_ID で渡す
# （ワークフローでは同じ名前の Secrets から渡している）
provider "conohavps" {}

# 認証情報は環境変数 OS_USER_ID / OS_PASSWORD / OS_TENANT_ID で渡す（値は CONOHAVPS_* と同じ）。
# ユーザーとテナントを ID で指定するので、ドメインはいらない
provider "openstack" {
  auth_url = "https://identity.c3j1.conoha.io/v3"
  region   = "c3j1"
  # 何も書かないと "default" になり、ユーザー ID と一緒にドメインが送られて
  # 「DomainID may not be provided when authenticating with a UserID」で失敗する
  default_domain = ""
}
