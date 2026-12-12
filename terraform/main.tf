data "openstack_compute_flavor_v2" "this" {
  count = var.flavor == "" ? 0 : 1
  name  = var.flavor
}

data "openstack_images_image_v2" "this" {
  count       = var.image == "" ? 0 : 1
  name        = var.image
  visibility  = "public"
  most_recent = true
}

# サーバーはボリュームからしか起動できない。サーバーを消してもボリュームは残るので、ここで管理して一緒に消す
resource "conohavps_volume" "boot" {
  name        = "${var.name}-boot"
  size        = var.volume_size
  volume_type = "c3j1-ds02-boot"
  # 名前を渡さない down では、引かずに仮の値にする（作らないので使われない）
  image_ref = try(data.openstack_images_image_v2.this[0].id, "unused")
}

# ルールは足さない。新規グループには外向き全許可だけが自動で付き、内向きは全部閉じている
resource "conohavps_securitygroup" "this" {
  name        = var.name
  description = "ephemeral GitHub Actions runner"
}

# キーペアも admin_pass も指定しない（SSH を使わない）
resource "conohavps_instance" "this" {
  instance_name_tag = var.name
  flavor_id         = try(data.openstack_compute_flavor_v2.this[0].id, "unused")

  block_device = [
    {
      uuid = conohavps_volume.boot.id
    }
  ]

  security_group = [
    {
      name = conohavps_securitygroup.this.name
    }
  ]

  user_data = base64encode(templatefile("${path.module}/templates/user_data.sh.tftpl", {
    repo_url           = var.repo_url
    registration_token = var.registration_token
    runner_name        = var.name
    runner_labels      = join(",", var.runner_labels)
    runner_version     = var.runner_version
    runner_sha256      = var.runner_sha256
    install_docker     = var.install_docker
  }))
}
