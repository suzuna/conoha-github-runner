# check.yml が user_data を仮の値で展開して shellcheck にかけるためのモジュール。
# Provider を使わず、何も作らない（認証情報なしで apply できる）
variable "install_docker" {
  type = bool
}

output "user_data" {
  value = templatefile("${path.module}/../../terraform/templates/user_data.sh.tftpl", {
    repo_url           = "https://github.com/example/example"
    registration_token = "EXAMPLETOKEN"
    runner_name        = "gha-1-1"
    runner_labels      = "example-1-1"
    runner_version     = "0.0.0"
    runner_sha256      = "0000000000000000000000000000000000000000000000000000000000000000"
    install_docker     = var.install_docker
  })
}
