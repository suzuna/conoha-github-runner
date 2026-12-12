variable "name" {
  description = "サーバー・ボリューム・セキュリティグループ・ランナーの名前"
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,200}$", var.name))
    error_message = "name に使えるのは英数字・ハイフン・アンダースコアだけ。"
  }
}

# 空なら名前を引かない。down の import と destroy でもデータソースは読まれるので、
# 名前が引けなくなっても（イメージが消えたなど）消せるように、down では渡さない
variable "flavor" {
  description = "フレーバー名（g2l-t-c2m1 など）"
  type        = string
  default     = ""
}

variable "image" {
  description = "イメージ名（vmi-ubuntu-26.04-amd64 など）"
  type        = string
  default     = ""
}

variable "volume_size" {
  description = "ブートボリュームのサイズ（GB）。512MB プランは 30、それ以外は 100 / 200 / 500"
  type        = number
  default     = 100

  validation {
    condition     = contains([30, 100, 200, 500], var.volume_size)
    error_message = "volume_size は 30 / 100 / 200 / 500 のどれか。"
  }
}

variable "repo_url" {
  description = "ランナーを登録するリポジトリの URL"
  type        = string
}

variable "registration_token" {
  description = "ランナーの登録トークン（1時間で失効）"
  type        = string
  sensitive   = true
}

variable "runner_labels" {
  description = "ランナーに付けるラベル（self-hosted などのデフォルトラベルは自動で付く）"
  type        = list(string)
}

variable "runner_version" {
  description = "actions/runner のバージョン"
  type        = string
  default     = "2.338.2"
}

variable "runner_sha256" {
  description = "actions-runner-linux-x64-<version>.tar.gz の SHA256"
  type        = string
  default     = "baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40"
}

variable "install_docker" {
  description = "Docker を入れて runner ユーザーを docker グループに入れるか（docker グループは実質 root）"
  type        = bool
  default     = false
}
